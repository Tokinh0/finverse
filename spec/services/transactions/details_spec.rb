require 'rails_helper'

# Synthetic documents only: 11.222.333/0001-81 and 529.982.247-25 are well-known test numbers.
RSpec.describe Transactions::Details do
  it 'reads a CNPJ and the name after it' do
    expect(described_class.call('PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO')).to eq(
      counterparty_document: '11222333000181', counterparty_document_kind: 'cnpj', counterparty_name: 'PADARIA EXEMPLO'
    )
  end

  it 'reads a formatted CNPJ' do
    expect(described_class.call('LIQUIDACAO BOLETO 11.222.333/0001-81 - ESCOLA EXEMPLO')).to include(
      counterparty_document: '11222333000181', counterparty_name: 'ESCOLA EXEMPLO'
    )
  end

  it 'reads a CPF and a masked CPF' do
    expect(described_class.call('TRANSFERÊNCIA 52998224725 MARIA EXEMPLO')).to eq(
      counterparty_document: '52998224725', counterparty_document_kind: 'cpf', counterparty_name: 'MARIA EXEMPLO'
    )
    expect(described_class.call('PAGAMENTO PIX ***.982.247-** JOAO EXEMPLO')).to include(
      counterparty_document: '***.982.247-**', counterparty_document_kind: 'masked_cpf'
    )
  end

  it 'ignores numbers that fail the check digits, such as phone numbers and ids' do
    expect(described_class.call('RECARGA CELULAR 62999990000')).to eq({})
    expect(described_class.call('PAGAMENTO PIX 11222333000180 LOJA')).to eq({})
    expect(described_class.call('DEBITO CONVENIOS ID 0020834214 AGUA')).to eq({})
  end

  it 'keeps the document without a name when nothing follows it' do
    expect(described_class.call('COD. BARRA 11222333000181')).to eq(
      counterparty_document: '11222333000181', counterparty_document_kind: 'cnpj'
    )
  end

  it 'recognizes the payment processor in CSV and PDF spellings' do
    expect(described_class.call('IFD*PIZZARIA EXEMPLO')).to eq(processor: 'ifood')
    expect(described_class.call('ifood  *IFD*PIZZARIA')).to eq(processor: 'ifood')
    expect(described_class.call('Ifd Pizzaria Exemplo')).to eq(processor: 'ifood')
    expect(described_class.call('IfdPizzaria Exemplo')).to eq(processor: 'ifood')
    expect(described_class.call('MP *LOJAEXEMPLO')).to eq(processor: 'mercado_pago')
    expect(described_class.call('DlUber Rides')).to eq(processor: 'dlocal')
    expect(described_class.call('PAG*BARDOEXEMPLO')).to eq(processor: 'pagseguro')
  end

  it 'does not take merchant names for processors' do
    %w[UBER*\ TRIP MPX\ STORE Mpx\ Store Tonhao\ Lanches Pagamento\ Loja Ifdex].each do |name|
      expect(described_class.call(name)).not_to have_key(:processor), name
    end
  end
end
