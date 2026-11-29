module Transactions
  # Reads what a statement line's name tells beyond the merchant, from the name alone:
  #
  #   "PAGAMENTO PIX 11222333000181 PADARIA EXEMPLO"  → CNPJ + counterparty name
  #   "TRANSFERÊNCIA 52998224725 MARIA EXEMPLO"       → CPF + counterparty name
  #   "PAGAMENTO PIX ***.982.247-** MARIA EXEMPLO"    → masked CPF + counterparty name
  #   "IFD*PIZZARIA EXEMPLO" / "Ifd Pizzaria Exemplo" → processor ifood
  #
  # CNPJs and CPFs must pass their check digits, so phone numbers and account ids are not
  # taken for documents. Nothing here leaves the app: CPFs are only kept to group a person's
  # transactions, never looked up.
  module Details
    CNPJ = %r{(?<!\d)(\d{2}\.?\d{3}\.?\d{3}/?\d{4}-?\d{2})(?!\d)}
    CPF = /(?<![\d.])(\d{3}\.?\d{3}\.?\d{3}-?\d{2})(?![\d.])/
    MASKED_CPF = /(\*{3}\.?\d{3}\.?\d{3}-?\*{2})/

    # Payment processors whose name prefixes the merchant's on card bills. CSV exports keep the
    # "*" ("IFD*PIZZARIA"); the PDF drops it ("Ifd Pizzaria", "IfdPizzaria"). Brands that are
    # the merchant themselves (UBER*, NETFLIX) are not processors.
    PROCESSORS = {
      "ifood" => %w[IFOOD IFD],
      "mercado_pago" => %w[MERCADOPAGO MP],
      "pagseguro" => %w[PAGSEGURO PAGBANK PAG PG],
      "dlocal" => %w[DLOCAL DL],
      "ebanx" => %w[EBANX EBN],
      "sumup" => %w[SUMUP],
      "stone" => %w[STONE],
      "ton" => %w[TON],
      "cielo" => %w[CIELO],
      "getnet" => %w[GETNET],
      "picpay" => %w[PICPAY],
      "paypal" => %w[PAYPAL]
    }.freeze

    module_function

    # @return [Hash] counterparty_document, counterparty_document_kind, counterparty_name, processor
    #   (keys present only when found)
    def call(name)
      name = name.to_s.squish
      document(name).merge(processor(name)).compact
    end

    def document(name)
      if (match = name.match(CNPJ)) && valid_cnpj?(digits = match[1].delete("^0-9"))
        found(name, match, digits, "cnpj")
      elsif (match = name.match(CPF)) && valid_cpf?(digits = match[1].delete("^0-9"))
        found(name, match, digits, "cpf")
      elsif (match = name.match(MASKED_CPF))
        found(name, match, match[1], "masked_cpf")
      else
        {}
      end
    end

    def processor(name)
      found = PROCESSORS.find { |_, prefixes| prefixes.any? { |prefix| prefixed?(name, prefix) } }
      found ? { processor: found.first } : {}
    end

    # "IFD*X", "IFD *X", "Ifd X" (word boundary) or "IfdX" (PDF glue: next letter is a capital).
    def prefixed?(name, prefix)
      !prefix_match(name, prefix).nil?
    end

    # The name without its processor prefix ("IFD*PIZZARIA" → "PIZZARIA"), or unchanged.
    def strip_processor(name)
      PROCESSORS.each_value do |prefixes|
        prefixes.each do |prefix|
          match = prefix_match(name, prefix)
          return name[match.end(0)..].strip if match
        end
      end
      name
    end

    def prefix_match(name, prefix)
      name.match(/\A#{prefix}\s*\*\s*/i) || name.match(/\A#{prefix}\s+(?=\S)/i) ||
        name.match(/\A#{prefix.capitalize}(?=[A-Z])/)
    end

    def found(name, match, document, kind)
      counterparty = name[match.end(0)..].to_s.squish.delete_prefix("-").strip
      { counterparty_document: document, counterparty_document_kind: kind, counterparty_name: counterparty.presence }
    end

    def valid_cnpj?(digits)
      return false if digits.size != 14 || digits.squeeze.size == 1

      numbers = digits.chars.map(&:to_i)
      [ 12, 13 ].all? do |size|
        weights = ([ 2, 3, 4, 5, 6, 7, 8, 9 ] * 2).first(size).reverse
        check_digit(numbers.first(size).zip(weights).sum { |n, w| n * w }) == numbers[size]
      end
    end

    def valid_cpf?(digits)
      return false if digits.size != 11 || digits.squeeze.size == 1

      numbers = digits.chars.map(&:to_i)
      [ 9, 10 ].all? do |size|
        sum = numbers.first(size).each_with_index.sum { |n, i| n * (size + 1 - i) }
        check_digit(sum) == numbers[size]
      end
    end

    def check_digit(sum)
      rest = sum % 11
      rest < 2 ? 0 : 11 - rest
    end
  end
end
