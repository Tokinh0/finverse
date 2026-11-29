class AddBankToMonthlyStatements < ActiveRecord::Migration[7.1]
  def up
    add_column :monthly_statements, :bank, :string
    # Every statement imported so far came from Sicredi, the only bank read until now.
    execute "UPDATE monthly_statements SET bank = 'sicredi'"
  end

  def down
    remove_column :monthly_statements, :bank
  end
end
