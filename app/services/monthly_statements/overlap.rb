module MonthlyStatements
  # Finds statement lines another statement already imported. Banks' monthly exports overlap at
  # the edges (Caixa's October file runs into early November, the November one starts on Oct 31),
  # and those few lines are too few for Import's whole-file duplicate check.
  #
  # Only checking accounts: card bills don't overlap, and an installment repeats the same date,
  # name and amount bill after bill. A line counts as already imported when another checking
  # account statement of the same bank has a transaction on the same day with the same amount,
  # direction and installment, and either both carry a time
  # and it is the same, or one name starts with the other (exports truncate names differently:
  # "PIX ENVIADO Loja" vs "Pix Enviado Loja Exemplo Ltda"). Each existing transaction excuses
  # at most one line, so identical purchases inside one file are all kept.
  class Overlap
    SKIPPED_ERROR = "already_imported_in_statement_".freeze

    def initialize(monthly_statement)
      @monthly_statement = monthly_statement
      @claimed = Set.new
    end

    # @param transaction [Transaction] built but not saved
    # @return [Transaction, nil] the existing transaction it repeats
    def match(transaction)
      return if @monthly_statement.bank.nil? || !@monthly_statement.checking_account?

      candidates(transaction).find do |existing|
        next false if @claimed.include?(existing.id)
        next false unless same_line?(existing, transaction)

        @claimed << existing.id
      end
    end

    private

    def candidates(transaction)
      Transaction.joins(:monthly_statement)
                 .where.not(monthly_statement_id: @monthly_statement.id)
                 .where(monthly_statements: { bank: @monthly_statement.bank, statement_kind: "checking_account" })
                 .where(transaction_date: transaction.transaction_date, transaction_type: transaction.transaction_type,
                        amount: transaction.amount.to_f.abs.round(2))
                 .order(:id)
    end

    def same_line?(existing, transaction)
      return false unless existing.installment.to_s == transaction.installment.to_s

      if existing.transaction_time.present? && transaction.transaction_time.present?
        existing.transaction_time == transaction.transaction_time
      else
        a = existing.parsed_name.to_s
        b = transaction.parsed_name.to_s
        a.present? && b.present? && (a.start_with?(b) || b.start_with?(a))
      end
    end
  end
end
