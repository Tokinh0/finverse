require 'rails_helper'

RSpec.describe Parsers::PdfParser do
  let(:statement) { statement_with_file(content: '%PDF-fake', filename: 'extrato.pdf', content_type: 'application/pdf') }

  before { create(:subcategory, :other) }

  it 'delegates to the layout parser that matches the first page' do
    reader = fake_pdf_reader(text: "Extrato de conta corrente\nPeríodo das movimentações", runs: [])
    allow(PDF::Reader).to receive(:new).and_return(reader)
    layout = instance_double(Parsers::SicrediAccountStatementPdf, call: true)
    allow(Parsers::SicrediAccountStatementPdf).to receive(:new).with(statement, reader).and_return(layout)

    described_class.new(statement).call

    expect(layout).to have_received(:call)
  end

  it 'parses the legacy one-line-per-transaction layout' do
    legacy_text = <<~TEXT
      Extrato
      02/01/2025 COMPRA MERCADO DOC123 -45,90 1.000,00
      03/01/2025 PAGTO FATURA DOC456 -10,00 990,00
      not a transaction line
    TEXT
    allow(PDF::Reader).to receive(:new).and_return(fake_pdf_reader(text: legacy_text, runs: []))

    described_class.new(statement).call

    expect(statement.transactions.pluck(:name, :amount, :transaction_type)).to eq([ [ 'COMPRA MERCADO', 45.9, 'debit' ] ])
    expect(statement.statement_kind).to eq('checking_account')
  end

  it 'stores positive legacy rows as credits even when no keyword says so' do
    legacy_text = <<~TEXT
      Extrato
      SALDO ANTERIOR 100,00
      02/01/2025 RESGATE APLIC. FINANC. DOC1 1.500,00 1.600,00
      03/01/2025 LOJA SEM REGRA DOC2 -45,90 1.554,10
    TEXT
    allow(PDF::Reader).to receive(:new).and_return(fake_pdf_reader(text: legacy_text, runs: []))

    described_class.new(statement).call

    expect(statement.transactions.order(:transaction_date).pluck(:name, :transaction_type)).to eq(
      [ [ 'RESGATE APLIC. FINANC.', 'credit' ], [ 'LOJA SEM REGRA', 'debit' ] ]
    )
  end

  it 'reads a legacy file as a card bill when its name and values say so' do
    bill = statement_with_file(content: '%PDF-fake', filename: 'fatura_cartao.pdf', content_type: 'application/pdf')
    text = <<~TEXT
      02/01/2025 MERCADO EXEMPLO DOC1 80,00 80,00
      03/01/2025 ESTORNO LOJA DOC2 -10,00 70,00
    TEXT
    allow(PDF::Reader).to receive(:new).and_return(fake_pdf_reader(text: text, runs: []))

    described_class.new(bill).call

    expect(bill.statement_kind).to eq('credit_card')
    expect(bill.transactions.order(:transaction_date).pluck(:name, :transaction_type)).to eq(
      [ [ 'MERCADO EXEMPLO', 'debit' ], [ 'ESTORNO LOJA', 'credit' ] ]
    )
  end

  it 'records the bank of a legacy file' do
    allow(PDF::Reader).to receive(:new).and_return(fake_pdf_reader(text: "02/01/2025 MERCADO DOC1 -45,90 1.000,00", runs: []))

    described_class.new(statement).call

    expect(statement.bank).to eq('sicredi')
  end

  it 'refuses a layout it cannot read instead of importing nothing' do
    allow(PDF::Reader).to receive(:new).and_return(fake_pdf_reader(text: "Outro Banco\nMovimentações", runs: []))

    expect { described_class.new(statement).call }.to raise_error(described_class::UnrecognizedLayout, /supported yet/)
  end

  it 'hands a Caixa app statement to its parser' do
    reader = fake_pdf_reader(text: "Extrato por Período\n01 de Dezembro de 2025, Segunda-feira\nSaldo do dia", runs: [])

    expect(described_class.layout_parser_for(reader)).to eq(Parsers::CaixaAccountStatementPdf)
  end

  it 'reads a PDF that is only images through OCR' do
    allow(PDF::Reader).to receive(:new).and_return(fake_pdf_reader(text: '', runs: []))
    ocr_text = "Extrato por período\nHistórico/Complemento\nSALDO ANTERIOR R$ 10,00 C\n" \
               "02/01/2026 - 10:00:00 021000 PIX ENVIADO Loja Exemplo **123.456/0*** 4,00 D 6,00 C\n"
    allow(Parsers::Ocr).to receive(:pages).and_return([ ocr_text ])

    described_class.new(statement).call

    expect(statement.transactions.pluck(:name, :amount)).to eq([ [ 'PIX ENVIADO Loja Exemplo', 4.0 ] ])
    expect(statement.bank).to eq('caixa')
  end

  it 'refuses an image-only PDF whose OCR text no layout knows' do
    allow(PDF::Reader).to receive(:new).and_return(fake_pdf_reader(text: '', runs: []))
    allow(Parsers::Ocr).to receive(:pages).and_return([ 'Outro banco' ])

    expect { described_class.new(statement).call }.to raise_error(described_class::UnrecognizedLayout)
  end
end
