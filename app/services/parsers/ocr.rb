require "open3"

module Parsers
  # Text of PDFs that are only pictures (no text layer), e.g. Caixa internet banking statements.
  # Each page is rendered with Ghostscript and read by Tesseract in Portuguese; both are
  # installed in the Docker image.
  module Ocr
    Unavailable = Class.new(StandardError)
    Failed = Class.new(StandardError)

    DPI = 300
    # Page segmentation "single uniform block": keeps each table row on one line.
    TESSERACT_ARGS = %w[-l por --psm 6].freeze

    module_function

    # @return [Array<String>] the text of each page, in order
    def pages(pdf_path)
      Dir.mktmpdir("ocr") do |dir|
        run!("gs", "-q", "-dNOPAUSE", "-dBATCH", "-dSAFER", "-sDEVICE=pnggray", "-r#{DPI}",
             "-sOutputFile=#{File.join(dir, 'page-%04d.png')}", pdf_path)
        Dir[File.join(dir, "page-*.png")].sort.map do |image|
          run!("tesseract", image, "stdout", *TESSERACT_ARGS)
        end
      end
    end

    # True when no page has a text layer, so only OCR can read the file.
    def needed?(reader)
      reader.pages.all? { |page| page.text.strip.empty? }
    end

    def run!(*command)
      out, err, status = Open3.capture3(*command)
      raise Failed, "#{command.first} failed: #{err.lines.last&.strip}" unless status.success?

      out
    rescue Errno::ENOENT
      raise Unavailable, I18n.t("statements.ocr_unavailable", tool: command.first)
    end
  end
end
