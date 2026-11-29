require 'rails_helper'

RSpec.describe Parsers::CaixaInternetBankingPdf do
  let(:header) do
    <<~TEXT
      CAIXA
      Extrato por período
      Período dos lançamentos 01/01/2026 até 31/01/2026
      SALDO ANTERIOR R$ 1.000,00 C
      Lançamentos Nr Doc Histórico/Complemento Favorecido CPF/CNPJ Valor Saldo
    TEXT
  end
  # Two days, oldest first; inside each day SALDO DIA, then the lines newest first.
  let(:days) do
    <<~TEXT
      03/01/2026 - 00:00:00 000000 SALDO DIA 0,00 C 1.010,00 C
      03/01/2026 - 15:58:47 031558 PIX ENVIADO Loja Exemplo **123.456/0*** 50,00 D 1.010,00 C
      03/01/2026 - 06:21:14 000000 CREDITO JUROS 60,00 C 1.060,00 C
      05/01/2026 - 00:00:00 000000 SALDO DIA 0,00 € 2.209,50 €
      05/01/2026 - 18:38:57 051838 PIX RECEBIDO Maria Exemplo *** 123.456*** 1.200,00 € 2.209,50 €
      05/01/2026 - 17:16:15 051716 PAG BOLETO IBC Empresa Exemplo **654.321/0*** 0,50 D 1.009,50
    TEXT
  end
  let(:statement) { create(:monthly_statement) }

  before { create(:subcategory, :other) }

  def parse(*pages)
    described_class.new(statement, pages).tap(&:call)
  end

  it 'detects its layout from the OCR text of the first page' do
    expect(described_class.matches?(header)).to be(true)
    expect(described_class.matches?("Extrato por Período\nSaldo do dia")).to be(false)
  end

  it 'reads each line, without the masked CPF/CNPJ, signed by its C/D marker' do
    parse(header + days)

    expect(statement.transactions.order(:transaction_date, :transaction_time).pluck(:transaction_date, :transaction_time, :name, :amount, :transaction_type)).to eq(
      [
        [ Date.new(2026, 1, 3), '06:21', 'CREDITO JUROS', 60.0, 'credit' ],
        [ Date.new(2026, 1, 3), '15:58', 'PIX ENVIADO Loja Exemplo', 50.0, 'debit' ],
        [ Date.new(2026, 1, 5), '17:16', 'PAG BOLETO IBC Empresa Exemplo', 0.5, 'debit' ],
        [ Date.new(2026, 1, 5), '18:38', 'PIX RECEBIDO Maria Exemplo', 1200.0, 'credit' ]
      ]
    )
    expect(statement).to have_attributes(bank: 'caixa', statement_kind: 'checking_account')
    expect(statement.summary_lines.failed).to be_empty
  end

  it 'reads days listed newest first, across pages' do
    newest_first = days.lines.each_slice(3).to_a.reverse
    parse(header + newest_first.first.join, newest_first.last.join)

    expect(statement.transactions.count).to eq(4)
    expect(statement.summary_lines.failed).to be_empty
  end

  it 'chains an open day listed above the closed ones' do
    open_day = "06/01/2026 - 09:00:00 060900 PIX ENVIADO Loja Exemplo **123.456/0*** 9,50 D 2.200,00 C\n"
    projected = "07/01/2026 - 00:00:00 000000 SALDO DIA 0,00 C 2.200,00 C\n"
    newest_first = days.lines.each_slice(3).to_a.reverse.flatten.join

    parse(header + open_day + "Lançamentos\n" + projected + newest_first)

    expect(statement.transactions.find_by(transaction_date: Date.new(2026, 1, 6)).amount).to eq(9.5)
    expect(statement.summary_lines.failed).to be_empty
  end

  it 'takes a misread amount from the balances around it and says so' do
    parse(header + days.sub('50,00 D', '58,00 D'))

    expect(statement.transactions.find_by(name: 'PIX ENVIADO Loja Exemplo').amount).to eq(50.0)
    line = JSON.parse(statement.summary_lines.processed.find { |l| l.content.include?('Loja Exemplo') }.content)
    expect(line.last).to eq('amount read by OCR: -58.00, taken from the balances: -50.00')
  end

  it 'takes an amount OCR garbled from the balances' do
    parse(header + days.sub('60,00 C', '6,0O0C'))

    expect(statement.transactions.find_by(name: 'CREDITO JUROS').amount).to eq(60.0)
  end

  it 'fails a line instead of changing its sign or size' do
    parse(header + days.sub('50,00 D', '50,00 C'))

    expect(statement.transactions.where(name: 'PIX ENVIADO Loja Exemplo')).to be_empty
    expect(statement.summary_lines.failed.pluck(:error)).to eq([ 'ocr_mismatch' ])
  end

  it 'fails a misread balance (two lines disagree) instead of guessing' do
    parse(header + days.sub('0,50 D 1.009,50', '0,50 D 1.019,50'))

    expect(statement.summary_lines.failed.pluck(:error)).to contain_exactly('ocr_mismatch', 'ocr_mismatch')
  end

  it "fails the day's newest line when its balance disagrees with SALDO DIA instead of correcting it" do
    parse(header + days.sub('50,00 D 1.010,00 C', '50,00 D 1.011,00 C'))

    expect(statement.summary_lines.failed.pluck(:error)).to eq([ 'ocr_mismatch' ])
    expect(statement.transactions.where(name: 'PIX ENVIADO Loja Exemplo')).to be_empty
  end

  it 'reports a dated line it cannot read and corrects nothing around it' do
    parse(header + days.sub(/^03\/01\/2026 - 06:21:14.*$/, '03/01/2026 - 06:21:14 garbled'))

    expect(statement.summary_lines.failed.pluck(:error)).to contain_exactly('unreadable_line', 'ocr_mismatch')
    expect(statement.transactions.where(name: 'PIX ENVIADO Loja Exemplo')).to be_empty
  end

  it 'skips lines a statement with an overlapping period already imported' do
    earlier = create(:monthly_statement)
    described_class.new(earlier, [ header.sub(/^SALDO ANTERIOR.*\n/, '') + days.lines.last(3).join ]).call
    earlier.save!

    parse(header + days)

    expect(statement.transactions.pluck(:name)).to contain_exactly('PIX ENVIADO Loja Exemplo', 'CREDITO JUROS')
    expect(statement.summary_lines.skipped.pluck(:error)).to eq([ "already_imported_in_statement_#{earlier.id}" ] * 2)
  end
end
