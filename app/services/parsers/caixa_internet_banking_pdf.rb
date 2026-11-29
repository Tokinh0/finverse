module Parsers
  # Caixa internet banking "Extrato por período" PDF. The file is only pictures of the table, so
  # it is read from OCR text (Parsers::Ocr), one line per row:
  #
  #   SALDO ANTERIOR R$ 1.000,00 C
  #   Lançamentos Nr Doc Histórico/Complemento Favorecido CPF/CNPJ Valor Saldo
  #   03/01/2026 - 00:00:00 000000 SALDO DIA 0,00 C 1.010,00 C
  #   03/01/2026 - 15:58:47 031558 PIX ENVIADO Loja Exemplo **123.456/0*** 50,00 D 1.010,00 C
  #   03/01/2026 - 06:21:14 000000 CREDITO JUROS 60,00 C 1.060,00 C
  #
  # Each day starts with its "SALDO DIA" row (the day's closing balance), then the day's lines
  # newest first, each with the balance after it. Days are listed oldest or newest first,
  # depending on how the statement was sorted.
  #
  # OCR can misread a digit, so every line is checked against that running balance: the balance
  # before a line (the next line's, or the previous day's closing one for the day's oldest line)
  # plus its amount must equal its own balance. When only the amount was misread (the line
  # disagrees but the balances around it agree with their neighbours), the amount is taken from
  # the balances and the summary line says so. Anything else that doesn't add up, and any dated
  # line OCR couldn't split into columns, becomes a failed summary line rather than a wrong or
  # missing transaction.
  class CaixaInternetBankingPdf < BaseParser
    BANK = "caixa"
    STATEMENT_KIND = "checking_account"

    # OCR often reads the "C" as "€" or "E", or drops it; only "D" (debit) changes the sign.
    VALUE = '(\d{1,3}(?:\.\d{3})*,\d{2})\s*([CDE€]*)'
    ROW = %r{\A(\d{2}/\d{2}/\d{4})\s*-\s*(\d{2}:\d{2}:\d{2})\s+(\d{6})\s+(.+?)\s+#{VALUE}\s+#{VALUE}\z}
    # A row whose amount OCR garbled ("6,722C") but whose balance is readable.
    ROW_WITHOUT_AMOUNT = %r{\A(\d{2}/\d{2}/\d{4})\s*-\s*(\d{2}:\d{2}:\d{2})\s+(\d{6})\s+(.+?)\s+\S*\d\S*\s+#{VALUE}\z}
    OPENING = /SALDO ANTERIOR\s+R\$\s*#{VALUE}/
    DAY_BALANCE = /\ASALDO DIA\b/
    DATED = %r{\A\d{2}/\d{2}/\d{4}\b}

    def self.matches?(first_page_text)
      first_page_text.include?("Extrato por período") && first_page_text.include?("Histórico/Complemento")
    end

    # @param page_texts [Array<String>] OCR text of each page
    def initialize(monthly_statement, page_texts)
      super(monthly_statement)
      @page_texts = page_texts
    end

    def call
      rows.each do |row|
        next create_failed_summary(row[:raw], row[:error]) if row[:error]

        create_transaction(
          {
            name: row[:name],
            amount: row[:amount],
            transaction_date: row[:date],
            transaction_time: row[:time],
            transaction_type: direction(row[:amount])
          },
          row[:raw]
        )
      end
    end

    # Transaction rows in the order printed; rows that failed carry an :error.
    def rows
      @rows ||= check_balances(parse_lines)
    end

    private

    def parse_lines
      @opening_balance = nil
      @page_texts.flat_map(&:lines).filter_map do |raw_line|
        line = clean(raw_line)
        if (opening = line.match(OPENING))
          @opening_balance ||= signed(*opening.captures)
          next
        end
        if (match = line.match(ROW))
          date, time, doc, description, amount, amount_side, balance, balance_side = match.captures
        elsif (match = line.match(ROW_WITHOUT_AMOUNT))
          date, time, doc, description, balance, balance_side = match.captures
        elsif line.match?(DATED)
          next { raw: [ line ], error: "unreadable_line", day_balance: false }
        else
          next
        end

        {
          raw: [ date, time, doc, description, amount ? "#{amount} #{amount_side}" : "?", "#{balance} #{balance_side}" ],
          day_balance: description.match?(DAY_BALANCE),
          date: parse_date(date),
          time: time[0, 5],
          name: name_from(description),
          amount: amount && signed(amount, amount_side),
          balance: signed(balance, balance_side)
        }
      end
    end

    # Groups rows into days (each starting at its SALDO DIA row), then checks every line against
    # the running balance, walking the days oldest first.
    def check_balances(lines)
      days = lines.slice_before { |l| l[:day_balance] }.map do |rows|
        close = rows.first[:day_balance] ? rows.shift : nil
        { close: close&.dig(:balance), date: close&.dig(:date) || rows.filter_map { |r| r[:date] }.max, rows: rows }
      end
      # Oldest first, whatever the print order (an open month also lists today's lines on top).
      chronological = days.each_with_index.sort_by { |day, index| [ day[:date] || Date.new(0), index ] }.map(&:first)

      previous_close = @opening_balance
      trusted = true
      chronological.each do |day|
        check_day(day[:rows], previous_close, trusted, day[:close])
        newest = day[:rows].find { |r| !r[:error] }&.dig(:balance)
        # The day's close is printed twice (SALDO DIA and its newest line): trust it when both agree.
        trusted = day[:close].nil? || newest.nil? || (day[:close] - newest).abs < 0.005
        previous_close = day[:close] || newest || previous_close
      end
      days.flat_map { |day| day[:rows] }
    end

    # rows: one day's lines, newest first. previous_close: the balance before the day's oldest line;
    # close: the day's SALDO DIA, which confirms the newest line's balance.
    def check_day(rows, previous_close, previous_trusted, close)
      rows.each { |r| r[:error] ||= "date_not_read" unless r[:error] || r[:date] }
      # A line OCR couldn't read leaves a gap in the chain: check, but never correct, around it.
      complete = rows.none? { |r| r[:error] == "unreadable_line" }
      readable = rows.reject { |r| r[:error] == "unreadable_line" }
      befores = readable.each_index.map { |i| i + 1 < readable.size ? readable[i + 1][:balance] : previous_close }
      wrong = readable.each_index.map do |i|
        readable[i][:amount].nil? ||
          (!befores[i].nil? && ((befores[i] + readable[i][:amount]) - readable[i][:balance]).abs >= 0.005)
      end

      readable.each_with_index do |line, i|
        next unless wrong[i]

        # Only this line disagrees, so both balances it uses agree with their neighbours: the
        # amount was misread, and the balances tell the real one.
        last = i == readable.size - 1
        newest_confirmed = !close.nil? && (close - line[:balance]).abs < 0.005
        isolated = (i.zero? ? newest_confirmed : !wrong[i - 1]) && (last ? previous_trusted : !wrong[i + 1])
        corrected = befores[i] && (line[:balance] - befores[i]).round(2)
        if complete && isolated && corrected && plausible_misread?(line[:amount], corrected)
          read = line[:amount] ? format("%.2f", line[:amount]) : "unreadable"
          line[:raw] += [ "amount read by OCR: #{read}, taken from the balances: #{format('%.2f', corrected)}" ]
          line[:amount] = corrected
        else
          line[:error] ||= line[:amount] ? "ocr_mismatch" : "amount_not_read"
          line[:raw] += [ "balance before: #{befores[i] ? format('%.2f', befores[i]) : '?'}" ]
        end
      end
    end

    # A misread digit or two, not a different line: same sign, and the digits differ in at most
    # two places. (An amount OCR couldn't read at all has nothing to compare.)
    def plausible_misread?(read, corrected)
      return true if read.nil?
      return false unless (read.negative? == corrected.negative?) && !corrected.zero?

      a = format("%.2f", read.abs).delete(".")
      b = format("%.2f", corrected.abs).delete(".")
      (a.length - b.length).abs <= 1 && edit_distance(a, b) <= 2
    end

    def edit_distance(a, b)
      row = (0..b.length).to_a
      a.each_char.with_index(1) do |ca, i|
        diagonal, row[0] = row[0], i
        b.each_char.with_index(1) do |cb, j|
          diagonal, row[j] = row[j], [ row[j] + 1, row[j - 1] + 1, diagonal + (ca == cb ? 0 : 1) ].min
        end
      end
      row[b.length]
    end

    # "PIX ENVIADO Loja Exemplo **123.456/0***" -> "PIX ENVIADO Loja Exemplo": the masked
    # CPF/CNPJ (the first word with a "*") and what follows it are dropped.
    def name_from(description)
      words = description.split
      cut = words.index { |w| w.include?("*") } || words.size
      words.first(cut).join(" ")
    end

    def clean(line)
      line.tr("|", " ")
          .gsub(/(\d),\.(\d)/, '\1.\2')         # "4,.322,29" -> "4.322,29"
          .gsub(/(\d)\s+,\s*(\d{2})/, '\1,\2')   # "12 ,50" -> "12,50"
          .squeeze(" ").strip
    end

    def signed(value, side)
      PdfTable.brl_to_f(value) * (side == "D" ? -1 : 1)
    end

    def parse_date(text)
      Date.strptime(text, "%d/%m/%Y")
    rescue Date::Error
      nil
    end
  end
end
