module Businesses
  # The merchant part of a statement name, normalized so the same place reads the same way
  # whichever statement or machine it came from:
  #
  #   "COMPRA DEBITO MASTER PADARIA EXEMPLO"  → "PADARIA EXEMPLO"
  #   "IFD*PIZZARIA EXEMPLO" / "Ifd Pizzaria Exemplo" → "PIZZARIA EXEMPLO"
  #   "PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO LTDA" → "PADARIA EXEMPLO"
  #   "UBER *UBER *TRIP" → "UBER TRIP"
  #
  # It drops what says how the money moved (PIX, debit card, boleto...), the processor prefix,
  # documents and other numbers, punctuation and company suffixes (LTDA, ME, EIRELI...).
  # Card statements truncate names, so equal keys are only the easy case;
  # Businesses::MergeSuggestions proposes the rest.
  module Descriptor
    # Longest first, so "PAGAMENTO PIX SICREDI" wins over "PAGAMENTO PIX".
    MOVEMENT_PREFIXES = [
      "COMPRA DEBITO MASTER", "COMPRA DEBITO VISA", "COMPRA DEBITO", "COMPRA CREDITO",
      "PAGAMENTO PIX SICREDI", "PAGAMENTO PIX", "RECEBIMENTO PIX SICREDI", "RECEBIMENTO PIX", "DEVOLUCAO PIX",
      "TRANSFERENCIA PIX", "TRANSFERENCIA", "TED", "DOC",
      "LIQUIDACAO BOLETO", "PAGAMENTO BOLETO", "PAGAMENTO DE BOLETO",
      "DEBITO AUTOMATICO", "DEBITO CONVENIOS"
    ].sort_by { -_1.size }.freeze
    COMPANY_SUFFIXES = %w[LTDA ME EPP EIRELI SA S/A MEI].freeze

    module_function

    COUNTRY_SUFFIXES = %w[BR BRA].freeze
    MIN_CITY_FRAGMENT = 4

    # @param cities [Array<String>] known city names (see KnownCities): card names end in the
    #   city, often cut short ("PADARIA EXEMPLO ANAPOL"), and that part is dropped.
    # @return [String, nil] nil when nothing but the movement words is left ("PAGAMENTO PIX")
    def key(name, cities: [])
      # Processors first: the PDF's glued "IfdPizzaria" is only recognizable before upcasing.
      text = strip_processors(I18n.transliterate(name.to_s).squish).upcase
      text = text.gsub(Transactions::Details::CNPJ, " ").gsub(Transactions::Details::MASKED_CPF, " ")
      text = text.gsub(/[^A-Z0-9 ]/, " ").gsub(/\d+/, " ").squish
      text = strip_movement(text)
      words = text.split.chunk_while { |a, b| a == b }.map(&:first) # "UBER UBER TRIP" → "UBER TRIP"
      words.pop while words.size > 1 && COUNTRY_SUFFIXES.include?(words.last)
      words = strip_city(words, cities)
      words.pop while words.size > 1 && COMPANY_SUFFIXES.include?(words.last)
      words.join(" ").presence
    end

    # Drops trailing words that spell a known city or its beginning ("SAO PAU" for "SAO PAULO"),
    # keeping at least one word.
    def strip_city(words, cities)
      cities.each do |city|
        (1...words.size).each do |from|
          tail = words[from..].join(" ")
          next unless tail.size >= MIN_CITY_FRAGMENT && city.start_with?(tail)

          return words[0...from]
        end
      end
      words
    end

    def normalize(text)
      I18n.transliterate(text.to_s).upcase.gsub(/[^A-Z ]/, " ").squish
    end

    def strip_movement(text)
      prefix = MOVEMENT_PREFIXES.find { |p| text == p || text.start_with?("#{p} ") }
      prefix ? text.delete_prefix(prefix).strip : text
    end

    # Processor prefixes can stack ("IFOOD *IFD*NONNA").
    def strip_processors(text)
      loop do
        stripped = Transactions::Details.strip_processor(text)
        return text if stripped == text

        text = stripped
      end
    end
  end
end
