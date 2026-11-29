module Businesses
  # "This name is not that business": moves one alias, with the transactions it identifies,
  # into a new business. The new business starts with no default subcategory, so the moved
  # transactions that had the old business's default go back to the keyword rules.
  module Split
    module_function

    # @return [Business] the new business
    def call(business_alias)
      business = business_alias.business
      raise ArgumentError, "a business needs at least one alias" if business.aliases.count < 2

      Business.transaction do
        identity_sample = nil
        cities = KnownCities.call
        moved = business.transactions.select do |transaction|
          identity = Identity.call(transaction, cities: cities)
          identity_sample ||= identity if identity&.key == business_alias.key
          identity&.key == business_alias.key
        end
        created = Business.create!(name: identity_sample&.name || business_alias.label, kind: identity_sample&.kind || "unknown")
        business_alias.update!(business: created)
        if business_alias.key.start_with?("cnpj:")
          root = business_alias.key.delete_prefix("cnpj:")
          business.locations.select { _1.cnpj.start_with?(root) }.each { _1.update!(business: created) }
        end
        Transaction.where(id: moved.map(&:id)).update_all(business_id: created.id, updated_at: Time.current)
        DefaultSubcategory.apply(created)
        created
      end
    end
  end
end
