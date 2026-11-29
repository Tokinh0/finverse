require 'rails_helper'

RSpec.describe 'Api::V1::Businesses' do
  let!(:fallback) { create(:subcategory, :other) }
  let(:food) { create(:subcategory, name: 'Food') }

  def assigned(name, **attrs)
    transaction = create(:transaction, name: name, **Transactions::Details.call(name), **attrs)
    Businesses::Assign.call([ transaction ])
    transaction.reload
  end

  describe 'GET /api/v1/businesses' do
    it 'lists businesses with totals, biggest spending first, and searches names, aliases and CNPJs' do
      small = assigned('COMPRA DEBITO MASTER LOJA PEQUENA', amount: 10)
      big = assigned('PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO', amount: 90, transaction_date: Date.new(2025, 3, 2))
      assigned('PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO', amount: 10, transaction_type: 'credit')

      get '/api/v1/businesses'

      expect(json['businesses'].pluck('id')).to eq([ big.business_id, small.business_id ])
      expect(json['businesses'].first).to include(
        'name' => 'PADARIA EXEMPLO', 'kind' => 'company',
        'locations' => [ a_hash_including('cnpj' => '11222333000181') ],
        'stats' => a_hash_including('transactions_count' => 2, 'spent' => 90.0, 'received' => 10.0, 'last_date' => '2025-03-02')
      )
      expect(json['meta']).to include('total_count' => 2, 'sort' => 'spent_desc')

      get '/api/v1/businesses', params: { q: '11222333' }
      expect(json['businesses'].pluck('id')).to eq([ big.business_id ])
      get '/api/v1/businesses', params: { q: 'pequena', sort: 'name_asc' }
      expect(json['businesses'].pluck('id')).to eq([ small.business_id ])
    end

    it "does not show another profile's businesses" do
      as_profile(create(:profile)) { create(:business, name: 'Elsewhere') }

      get '/api/v1/businesses'

      expect(json['businesses']).to be_empty
    end
  end

  describe 'GET /api/v1/businesses/:id' do
    it 'adds spending per month and the subcategories of its transactions' do
      transaction = assigned('COMPRA DEBITO MASTER PADARIA EXEMPLO', amount: 20, subcategory: food, transaction_date: Date.new(2025, 3, 2))

      get "/api/v1/businesses/#{transaction.business_id}"

      expect(json['monthly'].size).to eq(12)
      expect(json['monthly'].last).to eq('month' => '2025-03', 'count' => 1, 'spent' => 20.0)
      expect(json['subcategories']).to match([ a_hash_including('id' => food.id, 'count' => 1, 'amount' => 20.0) ])
    end
  end

  describe 'PATCH /api/v1/businesses/:id' do
    it 'saves name, notes and default subcategory, and says how many transactions moved' do
      transaction = assigned('COMPRA DEBITO MASTER PADARIA EXEMPLO')

      patch "/api/v1/businesses/#{transaction.business_id}",
            params: { business: { name: 'Padaria da esquina', notes: 'pão de queijo', default_subcategory_id: food.id } }, as: :json

      expect(response).to have_http_status(:ok)
      expect(json['business']).to include('name' => 'Padaria da esquina', 'notes' => 'pão de queijo', 'named_by_owner' => true,
                                          'default_subcategory' => a_hash_including('id' => food.id))
      expect(json['updated_count']).to eq(1)
    end

    it 'answers 422 for a blank name' do
      business = create(:business)

      patch "/api/v1/businesses/#{business.id}", params: { business: { name: '' } }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe 'merging' do
    it 'suggests, merges and rejects' do
      company = assigned('PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO')
      card = assigned('COMPRA DEBITO MASTER PADARIA EXEMPLO')

      get '/api/v1/businesses/merge_suggestions'
      expect(json).to contain_exactly(a_hash_including(
        'target' => a_hash_including('id' => company.business_id), 'other' => a_hash_including('id' => card.business_id),
        'reason' => 'same_name', 'confidence' => 1.0
      ))

      post '/api/v1/businesses/reject_merge', params: { alias_keys: json.first['alias_keys'] }, as: :json
      expect(response).to have_http_status(:no_content)
      get '/api/v1/businesses/merge_suggestions'
      expect(json).to be_empty

      post "/api/v1/businesses/#{company.business_id}/merge", params: { other_id: card.business_id }, as: :json
      expect(response).to have_http_status(:ok)
      expect(json['aliases'].size).to eq(2)
      expect(card.reload.business_id).to eq(company.business_id)
    end

    it 'refuses to merge a business into itself' do
      business = create(:business)

      post "/api/v1/businesses/#{business.id}/merge", params: { other_id: business.id }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe 'POST /api/v1/business_aliases/:id/split' do
    it 'moves the name into a new business, and refuses for the last name' do
      company = assigned('PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO')
      card = assigned('COMPRA DEBITO MASTER OUTRA LOJA')
      Businesses::Merge.call(company.business, card.business)
      business_alias = BusinessAlias.find_by!(key: 'name:OUTRA LOJA')

      post "/api/v1/business_aliases/#{business_alias.id}/split"
      expect(response).to have_http_status(:created)
      expect(card.reload.business_id).to eq(json['id'])

      post "/api/v1/business_aliases/#{business_alias.id}/split"
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe 'transactions' do
    it 'filters by business, shows it, and keeps a memo' do
      transaction = assigned('COMPRA DEBITO MASTER PADARIA EXEMPLO')
      create(:transaction, name: 'ANOTHER')

      get '/api/v1/transactions', params: { business_id: transaction.business_id }
      expect(json['transactions']).to contain_exactly(a_hash_including(
        'id' => transaction.id, 'business' => { 'id' => transaction.business_id, 'name' => 'Padaria Exemplo' }
      ))

      patch "/api/v1/transactions/#{transaction.id}/memo", params: { memo: ' birthday cake ' }, as: :json
      expect(json['memo']).to eq('birthday cake')
      patch "/api/v1/transactions/#{transaction.id}/memo", params: { memo: '' }, as: :json
      expect(transaction.reload.memo).to be_nil
    end
  end
end
