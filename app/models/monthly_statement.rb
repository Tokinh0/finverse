class MonthlyStatement < ApplicationRecord
  include ProfileOwned
  has_many :transactions, dependent: :destroy
  has_many :summary_lines, dependent: :destroy

  enum status: { unprocessed: "unprocessed", processed: "processed", failed: "failed" }
  enum statement_kind: { checking_account: "checking_account", credit_card: "credit_card" }
  # The bank that issued the file, set by the parser that read it.
  BANKS = %w[sicredi caixa].freeze
  enum bank: BANKS.index_by(&:itself), _prefix: true

  has_one_attached :file
end
