require "csv"

module Parsers
  class CsvParser < BaseParser
    BANK = "sicredi"
    STATEMENT_KIND = "credit_card"
    CSV_CONTENT_START_LINE = 15
    DESCRIPTIONS_TO_IGNORE = [ "PAG_FAT_DEB_CC" ]

    def call
      monthly_statement.file.open do |tempfile|
        csv_data = CSV.read(tempfile.path, headers: true, skip_blanks: true, liberal_parsing: true)
        csv_data.drop(CSV_CONTENT_START_LINE).each { |row| parse_row(row) }
      end
    end

    private

    def parse_row(row)
      fields = row.fields.compact
      parts = fields.join(";").split(";").map(&:strip)

      unless parts[0] =~ /^\d{2}\/\d{2}\/\d{4}$/
        return SummaryLine.find_or_create_by(
          status: "skipped",
          error: "malformed_row",
          content: parts,
          monthly_statement: monthly_statement
        )
      end

      name = parts[1]
      parsed_name = default_string_parse(name)
      return if DESCRIPTIONS_TO_IGNORE.any? { |w| parsed_name.include?(w) }

      # Charges are exported as "R$ 12,34"; refunds, credits and the bill payment as "R$ -12,34".
      raw_value_part1 = parts[3].gsub(/\D/, "")
      raw_value_part2 = parts[4].gsub(/\D/, "")
      return if raw_value_part1.blank? || raw_value_part2.blank?

      amount = "#{raw_value_part1}.#{raw_value_part2}".to_f
      amount = -amount if parts[3].include?("-")
      # The payment is already the checking account's outflow; counting it here would double it.
      return if Direction.card_payment?(amount, name)

      if name.blank? || amount.zero?
        return SummaryLine.find_or_create_by(
          status: "skipped",
          error: "name_or_amount_missing",
          content: parts,
          monthly_statement: monthly_statement
        )
      end

      new_entry = {
        name: name,
        amount: amount,
        transaction_date: DateTime.parse(parts[0]),
        transaction_type: direction(amount),
        installment: parts[2].to_s[%r{\A\d{1,2}/\d{1,2}\z}]
      }

      create_transaction(new_entry, parts)
    rescue StandardError => e
      SummaryLine.find_or_create_by(
        status: "failed",
        error: e.respond_to?(:message) ? e.message : e.to_s,
        content: parts,
        monthly_statement: monthly_statement
      )
    end
  end
end
