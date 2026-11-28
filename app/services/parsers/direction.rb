module Parsers
  # Turns a signed statement amount into a transaction type: "credit" is money coming in,
  # "debit" is money going out. Banks sign amounts from the point of view of the document:
  #
  # - checking account: the balance goes down on a debit, so outflows are negative
  #   ("- R$ 19,00") and inflows (PIX received, redemptions, salary) are positive.
  # - credit card bill: the bill goes up on a charge, so purchases are positive and
  #   refunds, reversals and fee credits are negative. Bill payments are negative too, but
  #   each card parser drops them (the checking account statement already has that outflow).
  #
  # Every parser passes the signed amount here, so the type never depends on keyword guesses
  # when the document already tells the direction.
  module Direction
    # A negative line on a card bill that is the bill being paid ("Pagamento 000000",
    # "Pag Fat Deb Cc", "Pagto fatura"), not a refund. Refunds read "Estorno ...", "Credito ...".
    CARD_PAYMENT = /\A\s*(pagamento|pagto|pag\.?\s+fat)\b/i

    module_function

    def card_payment?(signed_amount, name)
      signed_amount.negative? && name.to_s.match?(CARD_PAYMENT)
    end

    # @param signed_amount [Numeric] the amount exactly as signed in the document
    # @param statement_kind ["checking_account", "credit_card"]
    # @return ["credit", "debit"]
    def call(signed_amount, statement_kind)
      outflow = statement_kind.to_s == "credit_card" ? !signed_amount.negative? : signed_amount.negative?
      outflow ? "debit" : "credit"
    end
  end
end
