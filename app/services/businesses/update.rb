module Businesses
  # The owner's edits: name (then kept over automatic names), notes and the default subcategory,
  # which is applied to the business's transactions right away (see DefaultSubcategory).
  module Update
    Result = Struct.new(:business, :errors, :updated_count, keyword_init: true) do
      def success? = errors.blank?
    end

    module_function

    # @param attributes [Hash] :name, :notes, :default_subcategory_id (blank clears it)
    def call(business, attributes)
      attributes = attributes.symbolize_keys.slice(:name, :notes, :default_subcategory_id)
      attributes[:named_by_owner] = true if attributes.key?(:name) && attributes[:name] != business.name
      attributes[:default_subcategory_id] = attributes[:default_subcategory_id].presence if attributes.key?(:default_subcategory_id)
      default_changed = attributes.key?(:default_subcategory_id) &&
                        attributes[:default_subcategory_id].to_s != business.default_subcategory_id.to_s

      Business.transaction do
        return Result.new(business: business, errors: business.errors.to_hash(true)) unless business.update(attributes)

        updated = default_changed ? DefaultSubcategory.apply(business) : 0
        Result.new(business: business, updated_count: updated)
      end
    end
  end
end
