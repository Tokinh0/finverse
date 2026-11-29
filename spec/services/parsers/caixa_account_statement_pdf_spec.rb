require 'rails_helper'

RSpec.describe Parsers::CaixaAccountStatementPdf do
  let(:first_page_text) { "Extrato por Período\n02 de Março de 2026, Segunda-feira\nSaldo do dia" }
  # Same geometry as the app's export: title a few points above its amount, the counterparty
  # wrapped below with the day code on the right, then the day's balance.
  let(:runs) do
    [
      [ 24, 1000, 'Extrato por Período' ], [ 312, 980, 'Ordenar' ],
      [ 16, 950, '02 de Março de 2026, Segunda-feira' ],
      [ 82.8, 900, 'Pix Enviado' ], [ 290, 895, '-R$ 1.250,40' ],
      [ 82.8, 873, 'Loja Exemplo' ], [ 314, 867, '02MAR' ],
      [ 82.8, 851, 'Comercio Ltda' ],
      [ 82.8, 803, 'Pix Recebido' ], [ 300, 798, 'R$ 60,00' ],
      [ 82.8, 776, 'Maria Exemplo' ], [ 314, 770, '02MAR' ],
      [ 36, 720, 'Saldo do dia' ], [ 275, 720.3, 'R$ 809,60' ],
      [ 16, 680, '27 de Fevereiro de 2026, Sexta-feira' ],
      [ 82.8, 630, 'Credito Juros' ], [ 309, 625, 'R$ 0,36' ],
      [ 314, 597, '27FEV' ],
      [ 36, 560, 'Saldo do dia' ], [ 275, 560.3, 'R$ 2.000,00' ],
      [ 36, 500, 'Saldo Anterior' ], [ 275, 500.3, 'R$ 1.999,64' ],
      [ 151, 400, 'Compartilhar' ], [ 169, 300, 'Voltar' ]
    ]
  end
  let(:reader) { fake_pdf_reader(text: first_page_text, runs: runs) }
  let(:statement) { create(:monthly_statement) }

  before { create(:subcategory, :other) }

  it 'detects its layout from the first page' do
    expect(described_class.matches?(first_page_text)).to be(true)
    expect(described_class.matches?("Extrato de conta corrente\nPeríodo das movimentações")).to be(false)
  end

  it 'joins each title with its wrapped counterparty, dated by the day header' do
    described_class.new(statement, reader).call

    expect(statement.transactions.order(:transaction_date, :amount).pluck(:transaction_date, :name, :amount, :transaction_type)).to eq(
      [
        [ Date.new(2026, 2, 27), 'Credito Juros', 0.36, 'credit' ],
        [ Date.new(2026, 3, 2), 'Pix Recebido Maria Exemplo', 60.0, 'credit' ],
        [ Date.new(2026, 3, 2), 'Pix Enviado Loja Exemplo Comercio Ltda', 1250.4, 'debit' ]
      ]
    )
    expect(statement).to have_attributes(bank: 'caixa', statement_kind: 'checking_account')
    expect(statement.summary_lines.failed).to be_empty
  end

  it 'flags a day whose balance does not add up' do
    runs.reject! { |_, _, text| text == 'R$ 60,00' || text == 'Pix Recebido' || text == 'Maria Exemplo' }

    described_class.new(statement, fake_pdf_reader(text: first_page_text, runs: runs)).call

    failed = statement.summary_lines.failed
    expect(failed.pluck(:error)).to eq([ 'balance_mismatch' ])
    expect(JSON.parse(failed.first.content)).to include('date' => '2026-03-02', 'expected' => 749.6, 'printed' => 809.6)
  end

  it 'records a line before any day header as failed' do
    orphan = [ [ 82.8, 900, 'Pix Enviado' ], [ 290, 895, '-R$ 10,00' ] ]

    described_class.new(statement, fake_pdf_reader(text: first_page_text, runs: orphan)).call

    expect(statement.summary_lines.failed.pluck(:error)).to eq([ 'date_not_found' ])
  end
end
