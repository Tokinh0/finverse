require 'rails_helper'

RSpec.describe Businesses::Descriptor do
  it 'keeps only the merchant part of a statement name' do
    {
      'COMPRA DEBITO MASTER PADARIA EXEMPLO' => 'PADARIA EXEMPLO',
      'PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO LTDA' => 'PADARIA EXEMPLO',
      'PAGAMENTO PIX SICREDI ***.982.247-** MARIA EXEMPLO' => 'MARIA EXEMPLO',
      'IFD*PIZZARIA EXEMPLO' => 'PIZZARIA EXEMPLO',
      'Ifd Pizzaria Exemplo' => 'PIZZARIA EXEMPLO',
      'IfdPizzaria Exemplo' => 'PIZZARIA EXEMPLO',
      'ifood  *IFD*PIZZARIA' => 'PIZZARIA',
      'UBER *UBER *TRIP' => 'UBER TRIP',
      'Café Exemplo Ltda ME' => 'CAFE EXEMPLO',
      'LOJA EXEMPLO PARC 02/10' => 'LOJA EXEMPLO PARC'
    }.each { |name, key| expect(described_class.key(name)).to eq(key), name }
  end

  it 'drops a trailing known city, even cut short, and the country code' do
    cities = [ 'CIDADE EXEMPLO', 'SAO PAULO' ]

    expect(described_class.key('Pizzaria Exemplo Cidade Exemplo Bra', cities: cities)).to eq('PIZZARIA EXEMPLO')
    expect(described_class.key('COMPRA DEBITO MASTER PADARIA BOA CIDADE EX', cities: cities)).to eq('PADARIA BOA')
    expect(described_class.key('LOJA SAO', cities: cities)).to eq('LOJA SAO') # too short to be the city
    expect(described_class.key('SAO PAULO', cities: cities)).to eq('SAO PAULO') # never empties the name
  end

  it 'gives nothing when only the movement words are left' do
    expect(described_class.key('PAGAMENTO PIX')).to be_nil
    expect(described_class.key('PAGAMENTO PIX 11222333000181')).to be_nil
  end
end
