require 'rails_helper'

RSpec.describe Parsers::Direction do
  describe '.call' do
    it 'reads a checking account statement from the balance side: negative is money out' do
      expect(described_class.call(-19.0, 'checking_account')).to eq('debit')
      expect(described_class.call(1500.0, 'checking_account')).to eq('credit')
    end

    it 'reads a card bill from the bill side: positive is a charge, negative a refund' do
      expect(described_class.call(60.28, 'credit_card')).to eq('debit')
      expect(described_class.call(-10.0, 'credit_card')).to eq('credit')
    end
  end

  describe '.card_payment?' do
    it 'spots the negative bill payment line in its usual spellings' do
      expect(described_class.card_payment?(-1500, 'Pagamento 000000000')).to be(true)
      expect(described_class.card_payment?(-500, 'Pag Fat Deb Cc')).to be(true)
      expect(described_class.card_payment?(-500, 'PAGTO FATURA')).to be(true)
    end

    it 'leaves refunds, credits and positive lines alone' do
      expect(described_class.card_payment?(-10, 'Estorno Loja')).to be(false)
      expect(described_class.card_payment?(-58.33, 'Credito Anuidade Cartao')).to be(false)
      expect(described_class.card_payment?(30, 'Pagamento Online Loja')).to be(false)
    end
  end
end
