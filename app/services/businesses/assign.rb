module Businesses
  # Links transactions to their business (see Identity), creating the business, its alias and,
  # for a CNPJ, its location on first sight. Merges the owner made stick, because they moved the
  # aliases. A business's default subcategory is applied unless the owner already decided this
  # transaction (manual, accepted suggestion) or marked it "no idea".
  #
  # Build one instance per import or backfill: aliases and locations are cached.
  class Assign
    def self.call(transactions)
      new.tap { |assign| Array(transactions).each { assign.call(_1) } }
    end

    # @return [Business, nil]
    def call(transaction)
      identity = Identity.call(transaction, cities: cities)
      return unless identity

      business = find_or_create(identity)
      add_location(business, identity.cnpj) if identity.cnpj
      attributes = { business_id: business.id }
      attributes.merge!(DefaultSubcategory.attributes_for(transaction, business)) if business.default_subcategory_id
      transaction.update_columns(attributes.merge(updated_at: Time.current))
      business
    end

    private

    def find_or_create(identity)
      aliases[identity.key] ||= BusinessAlias.create!(
        key: identity.key, label: identity.label.truncate(255), source: identity.key.start_with?("name:") ? "name" : "document",
        business: Business.create!(name: identity.name.to_s.truncate(255), kind: identity.kind)
      )
      business = businesses[aliases[identity.key].business_id] ||= aliases[identity.key].business
      # A company first seen without a document (a card name) learns it is a company.
      business.update_columns(kind: identity.kind) if business.unknown? && identity.kind != "unknown"
      business
    end

    def add_location(business, cnpj)
      locations[cnpj] ||= BusinessLocation.create!(business: business, cnpj: cnpj)
    end

    def cities
      @cities ||= KnownCities.call
    end

    def aliases
      @aliases ||= BusinessAlias.all.index_by(&:key)
    end

    def businesses
      @businesses ||= {}
    end

    def locations
      @locations ||= BusinessLocation.all.index_by(&:cnpj)
    end
  end
end
