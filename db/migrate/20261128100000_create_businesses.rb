# Who a transaction was with. One business can show up under several names (each card
# machine or processor prints its own) and several CNPJs (branches share the first 8 digits),
# so identities live in business_aliases and CNPJs in business_locations; merging two
# businesses moves both, which keeps the owner's decision for future imports.
class CreateBusinesses < ActiveRecord::Migration[7.1]
  def change
    create_table :businesses do |t|
      t.references :profile, null: false, foreign_key: true
      t.string :name, null: false
      t.boolean :named_by_owner, null: false, default: false # automatic renames (e.g. a CNPJ lookup) leave it alone
      t.string :kind, null: false, default: "unknown"         # company, person, unknown
      t.text :notes                                           # the owner's "what I buy here"
      t.references :default_subcategory, foreign_key: { to_table: :subcategories, on_delete: :nullify }
      t.timestamps
    end

    create_table :business_aliases do |t|
      t.references :profile, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: true
      t.string :key, null: false     # "cnpj:11222333", "cpf:52998224725", "masked_cpf:982247:MARIA", "name:PADARIA EXEMPLO"
      t.string :label, null: false   # how it read on the statement, for the owner
      t.string :source, null: false  # document, name, manual
      t.timestamps
    end
    add_index :business_aliases, %i[profile_id key], unique: true

    create_table :business_locations do |t|
      t.references :profile, null: false, foreign_key: true
      t.references :business, null: false, foreign_key: true
      t.string :cnpj, null: false # all 14 digits: one per branch
      t.timestamps
    end
    add_index :business_locations, %i[profile_id cnpj], unique: true

    # "Not the same business": merge suggestions the owner rejected, by alias keys so a pair
    # stays rejected after either business is renamed or merged with something else.
    create_table :business_merge_rejections do |t|
      t.references :profile, null: false, foreign_key: true
      t.string :key_a, null: false
      t.string :key_b, null: false
      t.timestamps
    end
    add_index :business_merge_rejections, %i[profile_id key_a key_b], unique: true, name: "index_business_merge_rejections_on_pair"

    add_reference :transactions, :business, foreign_key: { on_delete: :nullify }
    add_column :transactions, :memo, :text # the owner's "I remember: ..." for this one transaction
  end
end
