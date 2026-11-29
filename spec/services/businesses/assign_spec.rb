require 'rails_helper'

RSpec.describe Businesses::Assign do
  before { create(:subcategory, :other) }

  def pix(name, **attrs)
    create(:transaction, name: name, **Transactions::Details.call(name), **attrs)
  end

  it 'groups the branches of a company by the CNPJ root, one location each' do
    first = pix('PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO')
    branch = pix('PAGAMENTO PIX 11222333000262 PADARIA EXEMPLO FILIAL')

    described_class.call([ first, branch ])

    business = first.reload.business
    expect(branch.reload.business).to eq(business)
    expect(business).to have_attributes(name: 'PADARIA EXEMPLO', kind: 'company')
    expect(business.locations.pluck(:cnpj)).to contain_exactly('11222333000181', '11222333000262')
    expect(business.aliases.pluck(:key)).to eq([ 'cnpj:11222333' ])
  end

  it 'tells people by CPF and everything else by the name on the statement' do
    person = pix('PAGAMENTO PIX 52998224725 MARIA EXEMPLO')
    card = create(:transaction, name: 'IFD*PIZZARIA EXEMPLO')
    same_card = create(:transaction, name: 'Ifd Pizzaria Exemplo')
    bare = create(:transaction, name: 'PAGAMENTO PIX')

    described_class.call([ person, card, same_card, bare ])

    expect(person.reload.business).to have_attributes(name: 'MARIA EXEMPLO', kind: 'person')
    expect(card.reload.business).to have_attributes(name: 'Pizzaria Exemplo', kind: 'unknown')
    expect(same_card.reload.business).to eq(card.business)
    expect(bare.reload.business).to be_nil
  end

  it 'learns cities from card bills to group names that end in one' do
    create(:transaction, name: 'OTHER', city: 'Cidade Exemplo')
    pdf = create(:transaction, name: 'Padaria Boa Cidade Exemplo Bra')
    debit = create(:transaction, name: 'COMPRA DEBITO MASTER PADARIA BOA CIDADE EX')

    described_class.call([ pdf, debit ])

    expect(debit.reload.business).to eq(pdf.reload.business)
  end

  it "applies the business's default subcategory, except to the owner's own decisions" do
    food = create(:subcategory, name: 'Food')
    business = create(:business, default_subcategory: food)
    create(:business_alias, business: business, key: 'name:PIZZARIA EXEMPLO')
    by_keyword = create(:transaction, name: 'IFD*PIZZARIA EXEMPLO', categorization_source: 'keyword')
    by_owner = create(:transaction, name: 'IFD*PIZZARIA EXEMPLO', categorization_source: 'manual')

    described_class.call([ by_keyword, by_owner ])

    expect(by_keyword.reload).to have_attributes(subcategory_id: food.id, categorization_source: 'business', business_id: business.id)
    expect(by_owner.reload).to have_attributes(categorization_source: 'manual', business_id: business.id)
    expect(by_owner.subcategory_id).not_to eq(food.id)
  end

  it 'links transactions as a statement is imported' do
    statement = statement_with_file(
      filename: 'fatura.csv', content_type: 'text/csv',
      content: sicredi_csv('05/01/2025;IFD*PIZZARIA EXEMPLO;;"R$ 60,28";;;Cartao final 1')
    )

    Parsers::CsvParser.new(statement).call

    expect(statement.transactions.first.business&.name).to eq('Pizzaria Exemplo')
  end
end
