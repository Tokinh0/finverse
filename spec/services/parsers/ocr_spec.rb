require 'rails_helper'

RSpec.describe Parsers::Ocr do
  def status(success) = instance_double(Process::Status, success?: success)

  it 'renders each page and returns its text, in page order' do
    allow(Open3).to receive(:capture3) do |*command|
      if command.first == 'gs'
        dir = File.dirname(command.find { |arg| arg.start_with?('-sOutputFile=') }.delete_prefix('-sOutputFile='))
        %w[0002 0001].each { |n| File.write(File.join(dir, "page-#{n}.png"), '') }
        [ '', '', status(true) ]
      else
        [ "text of #{File.basename(command[1])}", '', status(true) ]
      end
    end

    expect(described_class.pages('/tmp/statement.pdf')).to eq([ 'text of page-0001.png', 'text of page-0002.png' ])
    expect(Open3).to have_received(:capture3).with('tesseract', anything, 'stdout', '-l', 'por', '--psm', '6').twice
  end

  it 'explains when a tool is missing' do
    allow(Open3).to receive(:capture3).and_raise(Errno::ENOENT)

    expect { described_class.pages('/tmp/statement.pdf') }.to raise_error(described_class::Unavailable, /gs is not installed/)
  end

  it 'raises when a tool fails' do
    allow(Open3).to receive(:capture3).and_return([ '', "warning\nbad file\n", status(false) ])

    expect { described_class.pages('/tmp/statement.pdf') }.to raise_error(described_class::Failed, 'gs failed: bad file')
  end

  it 'is needed only when no page has text' do
    expect(described_class.needed?(fake_pdf_reader({ text: " \n", runs: [] }, { text: '', runs: [] }))).to be(true)
    expect(described_class.needed?(fake_pdf_reader({ text: '', runs: [] }, { text: 'Extrato', runs: [] }))).to be(false)
  end
end
