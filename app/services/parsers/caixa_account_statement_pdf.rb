module Parsers
  # Caixa app "Extrato por Período" PDF (shared from the phone app, usually one tall page):
  #
  #   01 de Dezembro de 2025, Segunda-feira
  #            Pix Enviado                     -R$ 42,00
  #            Loja Exemplo                       01DEZ
  #            Comercio Ltda
  #      Saldo do dia                    R$ 1.234,56
  #   ...
  #      Saldo Anterior                    R$ 1.000,00
  #
  # Days come newest first under a long date header. Each transaction is a title ("Pix Enviado",
  # "Credito Juros"...) with its signed amount beside it, then the counterparty wrapped over a
  # few lines, with the day code ("01DEZ") on the right. Rows are rebuilt from positioned text runs.
  class CaixaAccountStatementPdf < BaseParser
    BANK = "caixa"
    STATEMENT_KIND = "checking_account"

    MONTHS = %w[janeiro fevereiro marco abril maio junho julho agosto setembro outubro novembro dezembro].freeze
    DAY_HEADER = /\A(\d{1,2}) de (\p{L}+) de (\d{4})\b/
    BALANCE = /\ASaldo (do dia|Anterior)\b/
    AMOUNT = /\A(-)?\s*R\$\s*([\d.]+,\d{2})\z/
    LEFT_COLUMN_MAX_X = 60   # day headers and balance labels
    AMOUNT_MIN_X = 200       # amounts and day codes
    # A title sits a few points above its amount, the next wrapped line about 20 below.
    TITLE_TOLERANCE = 10
    BALANCE_TOLERANCE = 3

    def self.matches?(first_page_text)
      first_page_text.include?("Extrato por Período") &&
        first_page_text.include?("Saldo do dia") &&
        first_page_text.match?(/\d{2} de \p{L}+ de \d{4},/)
    end

    def initialize(monthly_statement, reader)
      super(monthly_statement)
      @reader = reader
    end

    def call
      rows.each do |row|
        next create_failed_summary(row[:raw], row[:error]) if row[:error]

        create_transaction(
          { name: row[:name], amount: row[:amount], transaction_date: row[:date], transaction_type: direction(row[:amount]) },
          row[:raw]
        )
      end
      balance_mismatches.each { |mismatch| create_failed_summary(mismatch, "balance_mismatch") }
    end

    # Every transaction row, in the order printed (newest first).
    def rows
      parse unless @rows
      @rows
    end

    # Days whose printed "Saldo do dia" doesn't equal the previous balance plus that day's
    # amounts: a sign that a line was lost (or cut off when the screen was captured).
    def balance_mismatches
      parse unless @days
      previous = @opening_balance
      @days.reverse.filter_map do |day|
        next previous = day[:balance] if previous.nil? || day[:balance].nil?

        expected = (previous + day[:amounts].sum).round(2)
        mismatch = { date: day[:date]&.iso8601, expected: expected, printed: day[:balance] } if (expected - day[:balance]).abs > 0.005
        previous = day[:balance]
        mismatch
      end
    end

    private

    def parse
      @rows = []
      @days = []
      @opening_balance = nil
      date = nil
      current = nil

      @reader.pages.each do |page|
        runs = page.runs(merge: true).sort_by { |r| [ -r.y, r.x ] }
        labels = runs.select { |r| r.x < LEFT_COLUMN_MAX_X && r.text.strip.match?(BALANCE) }
        amounts = runs.select { |r| r.x >= AMOUNT_MIN_X && r.text.strip.match?(AMOUNT) }
        balances, entry_amounts = amounts.partition { |a| labels.any? { |l| (l.y - a.y).abs <= BALANCE_TOLERANCE } }
        descriptions = runs.select { |r| r.x >= LEFT_COLUMN_MAX_X && r.x < AMOUNT_MIN_X }
        titles = entry_amounts.to_h do |amount|
          [ descriptions.min_by { |d| (d.y - amount.y).abs }, amount ]
        end
        titles.select! { |title, amount| title && (title.y - amount.y).abs <= TITLE_TOLERANCE }

        runs.each do |run|
          text = run.text.strip
          if run.x < LEFT_COLUMN_MAX_X && (match = text.match(DAY_HEADER))
            current = finish(current)
            date = header_date(*match.captures)
            @days << { date: date, amounts: [], balance: nil }
          elsif labels.include?(run)
            current = finish(current)
            record_balance(text, balances.find { |b| (b.y - run.y).abs <= BALANCE_TOLERANCE })
          elsif titles.key?(run)
            finish(current)
            current = { date: date, title: text, lines: [], amount_text: titles[run].text.strip }
          elsif current && descriptions.include?(run)
            current[:lines] << text
          end
        end
      end
      finish(current)
    end

    def finish(entry)
      return nil unless entry

      name = [ entry[:title], *entry[:lines] ].join(" ").squeeze(" ").strip
      raw = [ entry[:date]&.iso8601, name, entry[:amount_text] ]
      if entry[:date].nil?
        @rows << { raw: raw, error: "date_not_found" }
      else
        sign, value = entry[:amount_text].match(AMOUNT).captures
        amount = PdfTable.brl_to_f(value) * (sign ? -1 : 1)
        @days.last[:amounts] << amount
        @rows << { raw: raw, name: name, amount: amount, date: entry[:date] }
      end
      nil
    end

    def record_balance(label, amount_run)
      return unless amount_run

      sign, value = amount_run.text.strip.match(AMOUNT).captures
      balance = PdfTable.brl_to_f(value) * (sign ? -1 : 1)
      if label.start_with?("Saldo Anterior")
        @opening_balance = balance
      elsif @days.last
        @days.last[:balance] = balance
      end
    end

    def header_date(day, month_name, year)
      month = MONTHS.index(I18n.transliterate(month_name).downcase)
      month && Date.new(year.to_i, month + 1, day.to_i)
    rescue Date::Error
      nil
    end
  end
end
