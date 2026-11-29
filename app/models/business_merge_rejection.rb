# The owner said two businesses are not the same, so Businesses::MergeSuggestions stops proposing
# them. Stored by alias keys (sorted), which outlive renames and merges.
class BusinessMergeRejection < ApplicationRecord
  include ProfileOwned

  validates :key_a, :key_b, presence: true
  validates :key_b, uniqueness: { scope: %i[profile_id key_a] }

  def self.pair(key_a, key_b)
    a, b = [ key_a, key_b ].sort
    { key_a: a, key_b: b }
  end
end
