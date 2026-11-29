module Parsers
  class BaseParser
    include StringUtils

    # Optional entry keys a layout parser can fill, stored as they are.
    CAPTURED_COLUMNS = %i[city purchase_mode transaction_time installment].freeze

    attr_reader :monthly_statement

    def initialize(monthly_statement)
      @monthly_statement = monthly_statement
      monthly_statement.statement_kind = self.class::STATEMENT_KIND if self.class.const_defined?(:STATEMENT_KIND)
      monthly_statement.bank = self.class::BANK if self.class.const_defined?(:BANK)
    end

    def create_transaction(entry, raw_content)
      # Always a new record: identical purchases (same day, name and amount) are
      # legitimate separate transactions and must not be merged.
      transaction = Transaction.new(categorization.call(entry).merge(captured_details(entry)))
      transaction.monthly_statement = monthly_statement

      # The same line from another statement whose period overlaps this one: keep the first copy.
      if (existing = overlap.match(transaction))
        return SummaryLine.create!(
          monthly_statement: monthly_statement, status: "skipped",
          error: "#{MonthlyStatements::Overlap::SKIPPED_ERROR}#{existing.monthly_statement_id}", content: raw_content.to_json
        )
      end

      if transaction.save
        businesses.call(transaction)
        SummaryLine.find_or_create_by(
          monthly_statement: monthly_statement,
          status: "processed",
          parsed_transaction: transaction,
          content: raw_content.to_json
        )
      else
        SummaryLine.find_or_create_by(
          monthly_statement: monthly_statement,
          status: "failed",
          error: transaction.errors.full_messages.join(", "),
          content: raw_content.to_json
        )
      end
    end

    # "credit" (money in) or "debit" (money out) for an amount signed as the document prints it.
    def direction(signed_amount)
      Direction.call(signed_amount, monthly_statement.statement_kind)
    end

    # What the line says beyond name, date and amount: the parser's own columns (city, time...)
    # and what the name itself carries (CPF/CNPJ, counterparty, processor). See Transactions::Details.
    def captured_details(entry)
      Transactions::Details.call(entry[:name]).merge(entry.slice(*CAPTURED_COLUMNS).compact)
    end

    # One per import too: it caches aliases and creates businesses on first sight.
    def businesses
      @businesses ||= Businesses::Assign.new
    end

    def overlap
      @overlap ||= MonthlyStatements::Overlap.new(monthly_statement)
    end

    # One Categorization per import, so keywords and the fallback subcategory are loaded once
    # instead of once per row.
    def categorization
      @categorization ||= Categorization.new
    end

    def create_failed_summary(raw_content, error)
      SummaryLine.create!(
        monthly_statement: monthly_statement,
        status: "failed",
        error: error,
        content: raw_content.to_json
      )
    end
  end
end
