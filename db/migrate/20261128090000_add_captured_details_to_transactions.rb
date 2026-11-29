# What a statement line says beyond name, date and amount, kept to help the owner remember
# a purchase and, later, to group transactions into businesses. All optional: each layout
# prints a different subset.
class AddCapturedDetailsToTransactions < ActiveRecord::Migration[7.1]
  def change
    change_table :transactions, bulk: true do |t|
      t.string :counterparty_document      # CNPJ/CPF digits, or a masked CPF as printed ("***.123.456-**")
      t.string :counterparty_document_kind # cnpj, cpf, masked_cpf
      t.string :counterparty_name          # the name printed after the document (often truncated)
      t.string :processor                  # payment processor behind a card charge (ifood, mercado_pago...)
      t.string :city                       # card bills: the city the card machine reports
      t.string :purchase_mode              # card bills: online or in_person
      t.string :transaction_time           # card bills: "HH:MM" as printed (local time)
      t.string :installment                # "02/10" = 2nd of 10 installments
    end
    add_index :transactions, :counterparty_document
  end
end
