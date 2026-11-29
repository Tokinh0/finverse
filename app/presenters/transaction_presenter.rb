class TransactionPresenter
  def initialize(transaction, include_suggestion: true)
    @transaction = transaction
    @include_suggestion = include_suggestion
  end

  def as_json(*)
    subcategory = @transaction.subcategory
    category = subcategory&.category

    {
      id: @transaction.id,
      name: @transaction.name,
      parsed_name: @transaction.parsed_name,
      description: @transaction.description,
      amount: @transaction.amount.to_f,
      transaction_date: @transaction.transaction_date&.to_date&.iso8601,
      transaction_type: @transaction.transaction_type,
      categorization_source: @transaction.categorization_source,
      keyword_id: @transaction.keyword_id,
      unknown_marked: @transaction.marked_unknown?,
      monthly_statement_id: @transaction.monthly_statement_id,
      details: details,
      business: @transaction.business && { id: @transaction.business.id, name: @transaction.business.name },
      memo: @transaction.memo,
      subcategory: subcategory && { id: subcategory.id, name: subcategory.name, color_code: subcategory.color_code },
      category: category && { id: category.id, name: category.name, color_code: category.color_code },
      pending_suggestion: pending_suggestion
    }
  end

  private

  # What the statement line said beyond the name; nil values are left out.
  def details
    @transaction.slice(
      :counterparty_document, :counterparty_document_kind, :counterparty_name, :processor,
      :city, :purchase_mode, :transaction_time, :installment
    ).compact
  end

  def pending_suggestion
    return nil unless @include_suggestion

    suggestion = @transaction.pending_category_suggestion
    suggestion && CategorySuggestionPresenter.new(suggestion, include_transaction: false).as_json
  end
end
