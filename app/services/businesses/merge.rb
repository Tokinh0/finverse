module Businesses
  # "These are the same place": moves everything of `other` into `target` (transactions,
  # aliases, locations) and deletes `other`. Future imports follow, because the aliases moved.
  # The target keeps its name and default subcategory; it takes the other's when it has none,
  # and notes are joined.
  module Merge
    KIND_STRENGTH = %w[unknown person company].freeze

    module_function

    def call(target, other)
      raise ArgumentError, "a business cannot be merged into itself" if target.id == other.id

      Business.transaction do
        other.transactions.update_all(business_id: target.id, updated_at: Time.current)
        other.aliases.update_all(business_id: target.id, updated_at: Time.current)
        other.locations.update_all(business_id: target.id, updated_at: Time.current)
        target.update!(
          default_subcategory_id: target.default_subcategory_id || other.default_subcategory_id,
          notes: [ target.notes, other.notes ].compact_blank.join("\n\n").presence,
          kind: [ target.kind, other.kind ].max_by { KIND_STRENGTH.index(_1) }
        )
        other.reload.destroy!
        DefaultSubcategory.apply(target) if target.default_subcategory_id
        target
      end
    end
  end
end
