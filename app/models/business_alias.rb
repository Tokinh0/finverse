# One way a business shows up on statements. `key` is what Businesses::Assign looks up:
# "cnpj:<8-digit root>", "cpf:<11 digits>", "masked_cpf:<6 digits>:<name>" or "name:<descriptor>".
class BusinessAlias < ApplicationRecord
  include ProfileOwned

  belongs_to :business

  enum source: { document: "document", name: "name", manual: "manual" }, _prefix: :from

  validates :key, :label, presence: true
  validates :key, uniqueness: { scope: :profile_id }
end
