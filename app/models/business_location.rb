# One branch of a company: a full CNPJ (14 digits). Address and coordinates come with CNPJ lookups.
class BusinessLocation < ApplicationRecord
  include ProfileOwned

  belongs_to :business

  validates :cnpj, format: { with: /\A\d{14}\z/ }, uniqueness: { scope: :profile_id }
end
