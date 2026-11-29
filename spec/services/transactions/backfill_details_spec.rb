require 'rails_helper'

RSpec.describe Transactions::BackfillDetails do
  before { create(:subcategory, :other) }

  it 'fills what the name carries and leaves filled fields alone' do
    pix = create(:transaction, name: 'PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO')
    named = create(:transaction, name: 'PAGAMENTO PIX 52998224725 MARIA', counterparty_name: 'Maria (my note)')

    counts = described_class.call

    expect(pix.reload.slice(:counterparty_document, :counterparty_document_kind, :counterparty_name)).to eq(
      'counterparty_document' => '11222333000181', 'counterparty_document_kind' => 'cnpj', 'counterparty_name' => 'PADARIA EXEMPLO'
    )
    expect(named.reload.counterparty_name).to eq('Maria (my note)')
    expect(counts).to include(counterparty_document: 2, counterparty_name: 1)
    expect(described_class.call).to be_empty
  end

  it 'reads city, purchase mode, time and installment again from a stored card bill PDF' do
    statement = statement_with_file(content: '%PDF-fake', filename: 'fatura.pdf', content_type: 'application/pdf')
    statement.update!(statement_kind: 'credit_card')
    reader = fake_pdf_reader(
      text: "Mastercard Black final 1234\nResumo da fatura\nVencimento 10/01/2026",
      runs: [
        [ 40, 700, '23/dez 18:52' ], [ 110, 700, 'Cidade Exemplo' ], [ 167, 700, 'Presencial' ],
        [ 240, 700, 'Lanchonete Exemplo' ], [ 350, 700, '02/10' ], [ 500, 700, 'R$ 60,28' ]
      ]
    )
    allow(PDF::Reader).to receive(:new).and_return(reader)
    transaction = create(:transaction, monthly_statement: statement, name: 'Lanchonete Exemplo', amount: 60.28,
                                       transaction_date: Date.new(2025, 12, 23))

    described_class.call

    expect(transaction.reload.slice(:city, :purchase_mode, :transaction_time, :installment)).to eq(
      'city' => 'Cidade Exemplo', 'purchase_mode' => 'in_person', 'transaction_time' => '18:52', 'installment' => '02/10'
    )
  end

  it 'reads the installment of card bill CSV lines from their summary' do
    statement = statement_with_file(content: 'x', filename: 'fatura.csv', content_type: 'text/csv')
    statement.update!(statement_kind: 'credit_card')
    transaction = create(:transaction, monthly_statement: statement, name: 'LOJA PARCELADA')
    create(:summary_line, monthly_statement: statement, parsed_transaction: transaction, status: 'processed',
                          content: [ '05/01/2025', 'LOJA PARCELADA', '03/10', '"R$ 10', '50"' ].to_json)

    described_class.call

    expect(transaction.reload.installment).to eq('03/10')
  end
end
