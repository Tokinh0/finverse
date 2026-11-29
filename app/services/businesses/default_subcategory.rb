module Businesses
  # A business's default subcategory, set by the owner, applies to its transactions with source
  # "business": above keyword rules, below the owner's own per-transaction decisions.
  module DefaultSubcategory
    PROTECTED_SOURCES = %w[manual ai_accepted].freeze

    module_function

    # Columns to write on one transaction, or {} when it must keep what it has.
    def attributes_for(transaction, business)
      return {} if business.default_subcategory_id.nil? || protected?(transaction)

      { subcategory_id: business.default_subcategory_id, categorization_source: "business", keyword_id: nil }
    end

    def protected?(transaction)
      PROTECTED_SOURCES.include?(transaction.categorization_source) || transaction.marked_unknown?
    end

    # Applies the business's default to all its transactions, or (without a default) gives the
    # ones it had moved back to the keyword rules. @return [Integer] transactions changed
    def apply(business)
      transactions = business.transactions.reload.to_a
      if business.default_subcategory_id
        transactions.count do |transaction|
          attributes = attributes_for(transaction, business)
          next false if attributes.empty? || transaction.slice(*attributes.keys.map(&:to_s)).symbolize_keys == attributes

          transaction.update_columns(attributes.merge(updated_at: Time.current))
        end
      else
        categorization = Categorization.new
        transactions.select(&:categorized_by_business?).each do |transaction|
          result = categorization.call(name: transaction.name, amount: transaction.amount, transaction_type: transaction.transaction_type)
          transaction.update_columns(result.slice(:subcategory_id, :keyword_id, :categorization_source).merge(updated_at: Time.current))
        end.size
      end
    end
  end
end
