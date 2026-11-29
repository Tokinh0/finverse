class BusinessPresenter
  # @param stats [Hash, nil] this business's entry of Businesses::List.stats
  # @param overview [Hash, nil] Businesses::Overview (business page only)
  def initialize(business, stats: nil, overview: nil)
    @business = business
    @stats = stats
    @overview = overview
  end

  def as_json(*)
    subcategory = @business.default_subcategory
    {
      id: @business.id,
      name: @business.name,
      named_by_owner: @business.named_by_owner,
      kind: @business.kind,
      notes: @business.notes,
      default_subcategory: subcategory && { id: subcategory.id, name: subcategory.name, color_code: subcategory.color_code },
      aliases: @business.aliases.sort_by(&:id).map { |a| { id: a.id, key: a.key, label: a.label, source: a.source } },
      locations: @business.locations.sort_by(&:cnpj).map { |l| { id: l.id, cnpj: l.cnpj } },
      stats: stats_json(@stats || @overview&.dig(:stats))
    }.merge(@overview ? @overview.except(:stats) : {})
  end

  private

  def stats_json(stats)
    stats ||= {}
    {
      transactions_count: stats[:transactions_count] || 0,
      spent: stats[:spent] || 0.0,
      received: stats[:received] || 0.0,
      first_date: stats[:first_date]&.iso8601,
      last_date: stats[:last_date]&.iso8601
    }
  end
end
