namespace :transactions do
  desc "Re-derive debit/credit of checking account transactions from the sign printed in the statement. " \
       "Lists the changes; APPLY=1 saves them"
  task fix_direction: :environment do
    apply = ENV["APPLY"] == "1"

    Profile.find_each do |profile|
      Current.set(profile: profile) do
        lines = SummaryLine.processed.joins(:monthly_statement)
                           .where(monthly_statements: { statement_kind: "checking_account" })
                           .includes(:parsed_transaction).to_a
        amount_texts = lines.to_h { |line| [ line.id, (Array(JSON.parse(line.content)).last.to_s rescue "") ] }
        # A real checking statement always has outflows. One with no "-" at all was stored
        # unsigned (seeded demo data), so its signs say nothing.
        signed = lines.group_by(&:monthly_statement_id)
                      .select { |_, group| group.any? { |line| amount_texts[line.id].include?("-") } }.keys

        lines.each do |line|
          transaction = line.parsed_transaction
          amount_text = amount_texts[line.id]
          next unless transaction && signed.include?(line.monthly_statement_id) && amount_text.match?(/\d,\d{2}/)

          expected = Parsers::Direction.call(amount_text.include?("-") ? -1 : 1, "checking_account")
          next if transaction.transaction_type == expected

          puts "#{profile.name} / transaction #{transaction.id} (#{transaction.transaction_date.to_date}): " \
               "#{transaction.transaction_type} -> #{expected}"
          transaction.update_columns(transaction_type: expected) if apply
        end
      end
    end
    puts "Dry run: nothing saved. Run with APPLY=1 to save." unless apply
  end

  desc "Fill the captured details (CPF/CNPJ, counterparty, processor, card city, purchase mode, time, " \
       "installment) of transactions imported before they were stored. Only fills empty fields"
  task backfill_details: :environment do
    Profile.find_each do |profile|
      Current.set(profile: profile) do
        counts = Transactions::BackfillDetails.call
        puts "#{profile.name}: #{counts.map { |field, count| "#{field} #{count}" }.join(', ').presence || 'nothing to fill'}"
      end
    end
  end

  desc "Link transactions without a business to one (creating businesses as needed)"
  task assign_businesses: :environment do
    Profile.find_each do |profile|
      Current.set(profile: profile) do
        pending = Transaction.where(business_id: nil).order(:id).to_a
        assign = Businesses::Assign.call(pending)
        linked = Transaction.where(id: pending.map(&:id)).where.not(business_id: nil).count
        puts "#{profile.name}: #{linked} of #{pending.size} linked, #{Business.count} businesses" if assign
      end
    end
  end
end
