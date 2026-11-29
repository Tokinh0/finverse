module Businesses
  # Which business alias a transaction belongs to, strongest evidence first:
  #
  # - CNPJ: "cnpj:<first 8 digits>", so every branch of a company is one business; the full
  #   CNPJ becomes one of its locations.
  # - CPF: "cpf:<11 digits>", a person.
  # - masked CPF ("***.982.247-**"): its 6 digits plus the name printed next to it, since 6
  #   digits alone are shared by too many people.
  # - otherwise the statement name: "name:<Descriptor.key>".
  #
  # nil when there is nothing to tell the counterparty by ("PAGAMENTO PIX" alone).
  module Identity
    Result = Struct.new(:key, :label, :name, :kind, :cnpj, keyword_init: true)

    module_function

    # @param cities [Array<String>] KnownCities; pass it when calling in a loop
    def call(transaction, cities: KnownCities.call)
      document = transaction.counterparty_document
      counterparty = transaction.counterparty_name.presence
      descriptor = Descriptor.key(transaction.name, cities: cities)

      case transaction.counterparty_document_kind
      when "cnpj"
        Result.new(key: "cnpj:#{document[0, 8]}", label: [ document, counterparty ].compact.join(" "),
                   name: counterparty || descriptor || document, kind: "company", cnpj: document)
      when "cpf"
        Result.new(key: "cpf:#{document}", label: [ document, counterparty ].compact.join(" "),
                   name: counterparty || descriptor || document, kind: "person")
      when "masked_cpf"
        name_key = Descriptor.key(counterparty.to_s, cities: cities)
        Result.new(key: [ "masked_cpf", document.delete("^0-9"), name_key ].compact.join(":"),
                   label: [ document, counterparty ].compact.join(" "), name: counterparty || document, kind: "person")
      else
        descriptor && Result.new(key: "name:#{descriptor}", label: transaction.name.squish, name: descriptor.titleize, kind: "unknown")
      end
    end
  end
end
