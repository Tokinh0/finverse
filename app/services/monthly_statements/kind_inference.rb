module MonthlyStatements
  # Guesses whether a statement whose layout no parser recognizes is a checking account
  # statement or a credit card bill. The kind decides which sign means money out
  # (see Parsers::Direction), so it is worth getting right. Signals, strongest first:
  #
  # 1. content: phrases the bank prints in one kind's header ("Saldo anterior", "Total desta
  #    fatura"...). Single words are not enough: a checking statement has "PAGTO FATURA" rows
  #    and the card CSV header names the linked "Conta Corrente", so the kind with more hits wins.
  # 2. file name: words like "extrato"/"conta" or "fatura"/"cartao"
  # 3. values: on a checking statement most rows are outflows (negative); on a card bill
  #    most rows are charges (positive), with only a few negative refunds and payments.
  #
  # Falls back to checking_account, the layout the legacy PDF parser was written for.
  module KindInference
    CHECKING = "checking_account".freeze
    CREDIT_CARD = "credit_card".freeze

    CONTENT_HINTS = {
      CREDIT_CARD => [ /resumo d[ae] (fatura|despesas)/i, /total d(esta|a) fatura/i, /data de vencimento/i,
                       /pagamento m[ií]nimo/i, /cart[aã]o (de cr[eé]dito|mastercard|visa)/i ],
      CHECKING => [ /saldo (anterior|do dia|\(r\$\))/i, /conta corrente/i, /\bextrato\b/i ]
    }.freeze

    # Compared against whole words of the file name, so "sicredi" never reads as "credi(t)".
    FILENAME_HINTS = {
      CREDIT_CARD => %w[fatura cartao card credit credito creditcard mastercard visa],
      CHECKING => %w[extrato conta corrente checking debit debito account]
    }.freeze

    module_function

    # @param text [String, nil] the document text (or its first page)
    # @param filename [String, nil]
    # @param amounts [Array<Numeric>] the signed amounts found in the document
    # @return ["checking_account", "credit_card"]
    def call(text: nil, filename: nil, amounts: [])
      from_content(text.to_s) || from_filename(filename.to_s) || from_values(amounts) || CHECKING
    end

    def from_content(text)
      winner(CONTENT_HINTS.transform_values { |patterns| patterns.count { |p| text.match?(p) } })
    end

    def from_filename(filename)
      words = I18n.transliterate(filename).downcase.split(/[^a-z]+/)
      winner(FILENAME_HINTS.transform_values { |hints| (hints & words).size })
    end

    def from_values(amounts)
      negatives = amounts.count(&:negative?)
      positives = amounts.count(&:positive?)
      return if negatives == positives

      negatives > positives ? CHECKING : CREDIT_CARD
    end

    # The kind with more hits, or nil when nothing matched or both matched equally.
    def winner(scores)
      best, runner_up = scores.sort_by { |_, score| -score }
      best.first if best.last.positive? && best.last > runner_up.last
    end
  end
end
