require 'rails_helper'

RSpec.describe 'Business merge, split and update' do
  let!(:fallback) { create(:subcategory, :other) }
  let(:food) { create(:subcategory, name: 'Food') }

  def assigned(name)
    transaction = create(:transaction, name: name, subcategory: fallback, **Transactions::Details.call(name))
    Businesses::Assign.call([ transaction ])
    transaction.reload
  end

  describe Businesses::Merge do
    it 'moves transactions, aliases and locations, so future imports follow' do
      pix = assigned('PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO')
      card = assigned('COMPRA DEBITO MASTER PADARIA EXEMPLO ANAPOL')
      card.business.update!(notes: 'bread on sundays')

      described_class.call(pix.business, card.business)

      target = pix.business.reload
      expect(card.reload.business).to eq(target)
      expect(target.aliases.pluck(:key)).to contain_exactly('cnpj:11222333', 'name:PADARIA EXEMPLO ANAPOL')
      expect(target).to have_attributes(kind: 'company', notes: 'bread on sundays')
      expect(assigned('COMPRA DEBITO MASTER PADARIA EXEMPLO ANAPOL').business).to eq(target)
      expect(Business.count).to eq(1)
    end

    it "applies the target's default subcategory to what it receives" do
      target = assigned('PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO').business
      target.update!(default_subcategory: food)
      card = assigned('COMPRA DEBITO MASTER PADARIA EXEMPLO ANAPOL')

      described_class.call(target, card.business)

      expect(card.reload).to have_attributes(subcategory_id: food.id, categorization_source: 'business')
    end
  end

  describe Businesses::Split do
    it 'moves one name and its transactions into a new business' do
      pix = assigned('PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO')
      card = assigned('COMPRA DEBITO MASTER OUTRA LOJA')
      Businesses::Merge.call(pix.business, card.business)
      business_alias = BusinessAlias.find_by!(key: 'name:OUTRA LOJA')

      created = described_class.call(business_alias)

      expect(card.reload.business).to eq(created)
      expect(created).to have_attributes(name: 'Outra Loja')
      expect(pix.reload.business).not_to eq(created)
    end

    it 'refuses to split off the only name' do
      card = assigned('COMPRA DEBITO MASTER OUTRA LOJA')

      expect { described_class.call(card.business.aliases.first) }.to raise_error(ArgumentError)
    end
  end

  describe Businesses::Update do
    it 'keeps the name as the owner set it and applies the default subcategory right away' do
      card = assigned('COMPRA DEBITO MASTER PADARIA EXEMPLO')
      manual = assigned('COMPRA DEBITO MASTER PADARIA EXEMPLO')
      manual.update!(categorization_source: 'manual')

      result = described_class.call(card.business, name: 'Padaria da esquina', default_subcategory_id: food.id)

      expect(result).to be_success
      expect(result.updated_count).to eq(1)
      expect(card.business.reload).to have_attributes(name: 'Padaria da esquina', named_by_owner: true)
      expect(card.reload).to have_attributes(subcategory_id: food.id, categorization_source: 'business')
      expect(manual.reload.categorization_source).to eq('manual')
    end

    it 'gives transactions back to the keyword rules when the default is removed' do
      create(:keyword, name: 'PADARIA', subcategory: food)
      other = create(:subcategory, name: 'Other place')
      card = assigned('COMPRA DEBITO MASTER PADARIA EXEMPLO')
      described_class.call(card.business, default_subcategory_id: other.id)

      described_class.call(card.business, default_subcategory_id: '')

      expect(card.reload).to have_attributes(subcategory_id: food.id, categorization_source: 'keyword')
    end

    it 'reports validation errors' do
      business = create(:business)

      expect(described_class.call(business, name: '')).not_to be_success
    end
  end
end
