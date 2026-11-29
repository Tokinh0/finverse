# Who a transaction was with: a company (by CNPJ, all branches together), a person (by CPF) or,
# without a document, whatever the statement name says. See Businesses::Assign.
class Business < ApplicationRecord
  include ProfileOwned

  belongs_to :default_subcategory, class_name: "Subcategory", optional: true
  has_many :aliases, class_name: "BusinessAlias", dependent: :delete_all
  has_many :locations, class_name: "BusinessLocation", dependent: :delete_all
  has_many :transactions, dependent: :nullify

  enum kind: { company: "company", person: "person", unknown: "unknown" }

  validates :name, presence: true
end
