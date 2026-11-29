module Transactions
  # Fills the captured details of the current profile's transactions imported before they were
  # stored (see the AddCapturedDetailsToTransactions migration). Only empty fields are filled,
  # so running it again is harmless.
  #
  # - every transaction: what its name carries (Transactions::Details)
  # - card bill PDFs: city, purchase mode, time and installment, by reading the stored file
  #   again and matching its rows to the statement's transactions by day, name and amount
  # - card bill CSVs: the installment column, from the line kept in the summary
  class BackfillDetails
    FIELDS = %i[counterparty_document counterparty_document_kind counterparty_name processor
                city purchase_mode transaction_time installment].freeze

    def self.call
      new.call
    end

    def call
      @counts = Hash.new(0)
      MonthlyStatement.includes(file_attachment: :blob).find_each do |statement|
        columns = card_columns(statement)
        statement.transactions.includes(:summary_line).order(:id).each do |transaction|
          fill(transaction, Transactions::Details.call(transaction.name).merge(columns.call(transaction)))
        end
      end
      @counts
    end

    private

    def fill(transaction, details)
      blanks = details.slice(*FIELDS).select { |field, value| value.present? && transaction[field].blank? }
      return if blanks.empty?

      transaction.update_columns(blanks)
      blanks.each_key { |field| @counts[field] += 1 }
    end

    # A lambda giving each transaction the columns its statement's layout printed for it.
    def card_columns(statement)
      return csv_columns if statement.credit_card? && statement.file.content_type == "text/csv"
      return ->(_) { {} } unless statement.credit_card? && statement.file.attached?

      rows = card_pdf_rows(statement)
      return ->(_) { {} } unless rows

      by_key = rows.reject { |row| row[:ignored] || row[:error] }.group_by { |row| key(row[:date], row[:name], row[:amount]) }
      lambda do |transaction|
        row = by_key[key(transaction.transaction_date, transaction.name, transaction.amount)]&.shift
        row ? row.slice(*Parsers::BaseParser::CAPTURED_COLUMNS) : {}
      end
    end

    def card_pdf_rows(statement)
      statement.file.open do |file|
        reader = PDF::Reader.new(file.path)
        next unless Parsers::PdfParser.layout_parser_for(reader) == Parsers::SicrediCreditCardPdf

        Parsers::SicrediCreditCardPdf.new(statement, reader).rows
      end
    rescue ActiveStorage::FileNotFoundError, PDF::Reader::MalformedPDFError
      nil
    end

    def csv_columns
      lambda do |transaction|
        parts = JSON.parse(transaction.summary_line&.content.to_s) rescue []
        installment = Array(parts)[2].to_s[%r{\A\d{1,2}/\d{1,2}\z}]
        installment ? { installment: installment } : {}
      end
    end

    def key(date, name, amount)
      [ date.to_date, name.to_s.squish, amount.to_f.abs.round(2) ]
    end
  end
end
