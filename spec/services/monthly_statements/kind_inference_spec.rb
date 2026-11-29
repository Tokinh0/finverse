require 'rails_helper'

RSpec.describe MonthlyStatements::KindInference do
  it 'trusts header phrases first, even against the file name' do
    text = "Extrato (Período de 01/03/2025 a 31/03/2025)\nSALDO ANTERIOR 1.000,00\n10/03/2025 PAGTO FATURA MASTER -500,00"

    expect(described_class.call(text: text, filename: 'fatura.pdf')).to eq('checking_account')
  end

  it 'recognizes a card bill header even though it names the linked checking account' do
    text = "Conta Corrente ;0000-0\nCartão Mastercard Black\nData de Vencimento ;10/04/2025\nTotal desta fatura"

    expect(described_class.call(text: text)).to eq('credit_card')
  end

  it 'uses whole words of the file name when the content says nothing' do
    expect(described_class.call(filename: 'sicredi_debit_03_2025.pdf')).to eq('checking_account')
    expect(described_class.call(filename: 'Fatura-Cartão-março.pdf')).to eq('credit_card')
    expect(described_class.call(filename: 'sicredi_2025.pdf', amounts: [ -1, -2, 3 ])).to eq('checking_account')
  end

  it 'falls back to the sign of most values, then to checking account' do
    expect(described_class.call(amounts: [ 80, 25, -10 ])).to eq('credit_card')
    expect(described_class.call(amounts: [ -80, -25, 10 ])).to eq('checking_account')
    expect(described_class.call(amounts: [])).to eq('checking_account')
  end
end
