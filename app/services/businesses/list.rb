module Businesses
  # GET /businesses: every business with its totals, searchable and sortable.
  # Params: q (name, alias label or document), kind, sort (SORTS), page, per_page.
  class List
    SORTS = {
      "spent_desc" => "spent DESC NULLS LAST, businesses.id",
      "count_desc" => "transactions_count DESC NULLS LAST, businesses.id",
      "recent" => "last_date DESC NULLS LAST, businesses.id",
      "name_asc" => "LOWER(businesses.name), businesses.id"
    }.freeze
    PER_PAGE = 50

    Result = Struct.new(:businesses, :stats, :total_count, :page, :per_page, :sort, keyword_init: true)

    def self.call(params) = new(params).call

    # Totals per business id: count, spent (debits), received (credits), first and last date.
    def self.stats(scope = Transaction.all)
      scope.where.not(business_id: nil).group(:business_id).pluck(
        :business_id, Arel.sql("COUNT(*)"),
        Arel.sql("SUM(CASE WHEN transaction_type = 'debit' THEN amount ELSE 0 END)"),
        Arel.sql("SUM(CASE WHEN transaction_type = 'credit' THEN amount ELSE 0 END)"),
        Arel.sql("MIN(transaction_date)"), Arel.sql("MAX(transaction_date)")
      ).to_h do |id, count, spent, received, first, last|
        [ id, { transactions_count: count, spent: spent.to_f.round(2), received: received.to_f.round(2),
                first_date: first&.to_date, last_date: last&.to_date } ]
      end
    end

    def initialize(params)
      @params = params
    end

    def call
      scope = filtered
      total = scope.count
      page_records = scope.joins(totals_join).select("businesses.*").order(Arel.sql(SORTS.fetch(sort)))
                          .offset((page - 1) * per_page).limit(per_page).includes(:default_subcategory, :aliases, :locations).to_a
      Result.new(businesses: page_records, stats: self.class.stats(Transaction.where(business_id: page_records.map(&:id))),
                 total_count: total, page: page, per_page: per_page, sort: sort)
    end

    private

    attr_reader :params

    def filtered
      scope = Business.all
      scope = scope.where(kind: params[:kind]) if Business.kinds.key?(params[:kind].to_s)
      if params[:q].present?
        term = "%#{ActiveRecord::Base.sanitize_sql_like(params[:q].to_s.strip)}%"
        digits = params[:q].to_s.delete("^0-9")
        matching_aliases = BusinessAlias.where("label ILIKE ?", term).select(:business_id)
        matching_locations = digits.size >= 8 ? BusinessLocation.where("cnpj LIKE ?", "#{digits}%").select(:business_id) : BusinessLocation.none.select(:business_id)
        scope = scope.where("businesses.name ILIKE :term OR businesses.notes ILIKE :term", term: term)
                     .or(scope.where(id: matching_aliases)).or(scope.where(id: matching_locations))
      end
      scope
    end

    def totals_join
      <<~SQL.squish
        LEFT JOIN (
          SELECT business_id, COUNT(*) AS transactions_count, MAX(transaction_date) AS last_date,
                 SUM(CASE WHEN transaction_type = 'debit' THEN amount ELSE 0 END) AS spent
          FROM transactions WHERE profile_id = #{Integer(Current.profile.id)} AND business_id IS NOT NULL
          GROUP BY business_id
        ) totals ON totals.business_id = businesses.id
      SQL
    end

    def sort = SORTS.key?(params[:sort].to_s) ? params[:sort].to_s : "spent_desc"
    def page = [ params[:page].to_i, 1 ].max
    def per_page = params[:per_page].present? ? params[:per_page].to_i.clamp(1, 200) : PER_PAGE
  end
end
