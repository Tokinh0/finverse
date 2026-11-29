module Businesses
  # Everything the business page shows besides its transactions list: totals, spending per
  # month (the 12 months up to its last transaction) and how its transactions are categorized.
  module Overview
    MONTHS = 12

    module_function

    def call(business)
      transactions = business.transactions
      stats = List.stats(transactions)[business.id] || { transactions_count: 0, spent: 0.0, received: 0.0 }
      { stats: stats, monthly: monthly(transactions, stats[:last_date]), subcategories: subcategories(transactions) }
    end

    def monthly(transactions, last_date)
      return [] unless last_date

      from = last_date.beginning_of_month << (MONTHS - 1)
      totals = transactions.debit.where(transaction_date: from..last_date.end_of_month)
                           .group(Arel.sql("to_char(transaction_date, 'YYYY-MM')"))
                           .pluck(Arel.sql("to_char(transaction_date, 'YYYY-MM')"), Arel.sql("COUNT(*)"), Arel.sql("SUM(amount)"))
                           .to_h { |month, count, sum| [ month, { count: count, spent: sum.to_f.round(2) } ] }
      (0...MONTHS).map { (from >> _1).strftime("%Y-%m") }.map { { month: _1, **totals.fetch(_1, { count: 0, spent: 0.0 }) } }
    end

    def subcategories(transactions)
      counts = transactions.group(:subcategory_id).pluck(:subcategory_id, Arel.sql("COUNT(*)"), Arel.sql("SUM(amount)"))
      by_id = Subcategory.where(id: counts.map(&:first)).includes(:category).index_by(&:id)
      counts.sort_by { -_2 }.map do |id, count, sum|
        subcategory = by_id[id]
        { id: id, name: subcategory&.name, category_name: subcategory&.category&.name, color_code: subcategory&.color_code,
          count: count, amount: sum.to_f.round(2) }
      end
    end
  end
end
