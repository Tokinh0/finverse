require 'rails_helper'

RSpec.describe MonthlyStatements::Overlap do
  let(:october) { create(:monthly_statement, bank: 'caixa', statement_kind: 'checking_account') }
  let(:november) { create(:monthly_statement, bank: 'caixa', statement_kind: 'checking_account') }
  let(:day) { Date.new(2026, 10, 31) }
  let!(:existing) do
    create(:transaction, monthly_statement: october, name: 'DEB PIX CHAVE Loja Exemplo', amount: 16.4,
                         transaction_type: 'debit', transaction_date: day, transaction_time: '23:42')
  end

  def line(**attrs)
    Transaction.new({ monthly_statement: november, name: 'DEB PIX CHAVE Loja Exemplo', amount: 16.4,
                      transaction_type: 'debit', transaction_date: day, transaction_time: '23:42' }.merge(attrs))
  end

  it 'finds the same line in another statement of the same bank' do
    expect(described_class.new(november).match(line)).to eq(existing)
  end

  it 'needs the same day, amount, direction and time' do
    overlap = described_class.new(november)

    expect(overlap.match(line(transaction_date: day + 1))).to be_nil
    expect(overlap.match(line(amount: 16.5))).to be_nil
    expect(overlap.match(line(transaction_type: 'credit'))).to be_nil
    expect(overlap.match(line(transaction_time: '23:43'))).to be_nil
  end

  it 'compares names when either line has no time, allowing a truncated one' do
    overlap = described_class.new(november)

    expect(overlap.match(line(transaction_time: nil, name: 'Deb Pix Chave Loja'))).to eq(existing)
    expect(described_class.new(november).match(line(transaction_time: nil, name: 'OUTRA LOJA'))).to be_nil
  end

  it 'lets each existing transaction excuse only one line' do
    overlap = described_class.new(november)

    expect(overlap.match(line)).to eq(existing)
    expect(overlap.match(line)).to be_nil
  end

  it 'needs the same installment' do
    expect(described_class.new(november).match(line(installment: '02/10'))).to be_nil
  end

  it 'ignores other banks, card bills and statements without a bank' do
    expect(described_class.new(create(:monthly_statement, bank: 'sicredi', statement_kind: 'checking_account')).match(line)).to be_nil
    card = create(:monthly_statement, bank: 'caixa', statement_kind: 'credit_card')
    october.update!(statement_kind: 'credit_card')
    expect(described_class.new(card).match(line(monthly_statement: card))).to be_nil
    expect(described_class.new(create(:monthly_statement)).match(line)).to be_nil
  end
end
