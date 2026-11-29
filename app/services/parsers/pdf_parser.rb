require "pdf-reader"

module Parsers
  class PdfParser < BaseParser
    DESCRIPTIONS_TO_IGNORE = [ "PAGTO_FATURA" ]
    # The legacy one-line-per-transaction layout below is an older Sicredi extrato.
    BANK = "sicredi"
    # One class per bank layout. To support another bank, add a class with `.matches?(first_page_text)`
    # and `#call` that sets BANK and STATEMENT_KIND, and register it here.
    LAYOUT_PARSERS = [ SicrediAccountStatementPdf, SicrediCreditCardPdf, CaixaAccountStatementPdf ].freeze
    # Layouts of PDFs that are only pictures: matched on, and read from, the OCR text of each page.
    OCR_LAYOUT_PARSERS = [ CaixaInternetBankingPdf ].freeze

    UnrecognizedLayout = Class.new(StandardError)

    def call
      Tempfile.create([ "upload", ".pdf" ]) do |tmp|
        tmp.binmode
        tmp.write(monthly_statement.file.download)
        tmp.flush
        tmp.rewind

        reader = PDF::Reader.new(tmp)
        layout_parser = self.class.layout_parser_for(reader)
        next layout_parser.new(monthly_statement, reader).call if layout_parser
        next parse_with_ocr(tmp.path) if Ocr.needed?(reader)

        # Legacy Sicredi extrato layout (one transaction per text line).
        parse_legacy(reader)
      end
    end

    def self.layout_parser_for(reader)
      first_page_text = reader.pages.first&.text.to_s
      LAYOUT_PARSERS.find { |parser| parser.matches?(first_page_text) }
    end

    private

    def parse_with_ocr(path)
      pages = Ocr.pages(path)
      parser = OCR_LAYOUT_PARSERS.find { |candidate| candidate.matches?(pages.first.to_s) }
      raise UnrecognizedLayout, I18n.t("statements.unrecognized_layout") unless parser

      parser.new(monthly_statement, pages).call
    end

    def create_summary(status:, content:, error:)
      SummaryLine.create!(monthly_statement: monthly_statement, status: status, content: content.to_json, error: error)
    end

    def parse_legacy(reader)
      text = reader.pages.map(&:text).join("\n")
      rows = text.lines.map(&:strip).reject(&:empty?).filter_map { |line| parse_line(line) }
      # Nothing looked like a transaction line: a bank or layout we don't read yet.
      raise UnrecognizedLayout, I18n.t("statements.unrecognized_layout") if rows.empty?

      # No layout parser vouched for this file, so infer its kind: it decides which sign is money out.
      monthly_statement.statement_kind = MonthlyStatements::KindInference.call(
        text: text, filename: monthly_statement.file.filename.to_s, amounts: rows.filter_map { |row| row[:amount] }
      )

      rows.each do |row|
        next create_summary(status: "failed", content: row[:line], error: row[:error]) if row[:error]

        entry = row[:entry].merge(transaction_type: direction(row[:entry][:amount]))
        create_transaction(entry, row[:raw])
      rescue StandardError => e
        create_summary(status: "failed", content: row[:line], error: e.message)
      end
    end

    def parse_line(line)
      return unless line =~ /^\d{2}\/\d{2}\/\d{4}/

      match = line.match(
        /^(\d{2}\/\d{2}\/\d{4})\s+(.+?)\s+(?:\S+\s+)?(-?\d{1,3}(?:\.\d{3})*,\d{2})\s+(-?\d{1,3}(?:\.\d{3})*,\d{2})?$/
      )
      return unless match

      date_str = match[1]
      raw_description = match[2].strip
      parsed_name = raw_description.upcase.gsub(/\s+/, "_")
      return if DESCRIPTIONS_TO_IGNORE.any? { |w| parsed_name.include?(w) }

      amount_str = match[3]
      amount = amount_str.gsub(".", "").gsub(",", ".").to_f

      {
        amount: amount,
        raw: [ date_str, raw_description, amount_str ],
        entry: {
          name: raw_description,
          parsed_name: parsed_name,
          amount: amount,
          transaction_date: Date.strptime(date_str, "%d/%m/%Y")
        }
      }
    rescue StandardError => e
      { line: line, error: e.message }
    end
  end
end
