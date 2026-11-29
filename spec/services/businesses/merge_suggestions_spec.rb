require 'rails_helper'

RSpec.describe Businesses::MergeSuggestions do
  before { create(:subcategory, :other) }

  def business_for(name, count: 1)
    transactions = Array.new(count) { create(:transaction, name: name, **Transactions::Details.call(name)) }
    Businesses::Assign.call(transactions)
    transactions.first.reload.business
  end

  it 'proposes a name cut short or ending in a city fragment, the bigger business as target' do
    full = business_for('Lanchonete Exemplo Ltda', count: 3)
    cut = business_for('LANCHONETE EXEMPLO L')

    suggestion = described_class.call.sole

    expect(suggestion).to have_attributes(target: full, other: cut, reason: 'name_prefix')
    expect(suggestion.confidence).to be_between(0.5, 1)
  end

  it 'proposes a document business and a card name that read the same' do
    company = business_for('PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO', count: 2)
    card = business_for('COMPRA DEBITO MASTER PADARIA EXEMPLO')

    expect(described_class.call.sole).to have_attributes(target: company, other: card, reason: 'same_name', confidence: 1.0)
  end

  it 'leaves out different documents, short prefixes and rejected pairs' do
    business_for('PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO')
    business_for('PAGAMENTO PIX 52998224725 PADARIA EXEMPLO')
    business_for('BAR')
    business_for('BAR DO EXEMPLO')
    business_for('LOJA EXEMPLO CENTRO')
    business_for('LOJA EXEMPLO CENTRO SUL')
    expect(described_class.call.size).to eq(1)

    described_class.reject(described_class.call.sole.alias_keys)

    expect(described_class.call).to be_empty
  end
end
