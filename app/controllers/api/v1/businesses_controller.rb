module Api::V1
  class BusinessesController < ApplicationController
    # GET /businesses?q=&kind=&sort=&page=&per_page=
    def index
      result = Businesses::List.call(params.permit(:q, :kind, :sort, :page, :per_page))
      render json: {
        businesses: result.businesses.map { |b| BusinessPresenter.new(b, stats: result.stats[b.id]) },
        meta: { total_count: result.total_count, page: result.page, per_page: result.per_page, sort: result.sort }
      }
    end

    def show
      business = Business.includes(:aliases, :locations, :default_subcategory).find(params[:id])
      render json: BusinessPresenter.new(business, overview: Businesses::Overview.call(business))
    end

    # Body: { business: { name, notes, default_subcategory_id } }
    def update
      business = Business.find(params[:id])
      result = Businesses::Update.call(business, params.require(:business).permit(:name, :notes, :default_subcategory_id).to_h)
      if result.success?
        render json: { business: BusinessPresenter.new(business.reload, overview: Businesses::Overview.call(business)),
                       updated_count: result.updated_count }
      else
        render json: { errors: result.errors }, status: :unprocessable_content
      end
    end

    # POST /businesses/:id/merge  Body: { other_id } — moves the other business into this one
    def merge
      target = Business.find(params[:id])
      other = Business.find(params.require(:other_id))
      return render(json: { errors: { other_id: [ I18n.t("businesses.errors.merge_itself") ] } }, status: :unprocessable_content) if target == other

      Businesses::Merge.call(target, other)
      render json: BusinessPresenter.new(target.reload, overview: Businesses::Overview.call(target))
    end

    # GET /businesses/merge_suggestions
    def merge_suggestions
      counts = Transaction.where.not(business_id: nil).group(:business_id).count
      suggestions = Businesses::MergeSuggestions.call(counts: counts)
      stats = Businesses::List.stats(Transaction.where(business_id: suggestions.flat_map { [ _1.target.id, _1.other.id ] }))
      render json: suggestions.map { |s|
        { target: BusinessPresenter.new(s.target, stats: stats[s.target.id]), other: BusinessPresenter.new(s.other, stats: stats[s.other.id]),
          confidence: s.confidence, reason: s.reason, alias_keys: s.alias_keys }
      }
    end

    # POST /businesses/reject_merge  Body: { alias_keys: [a, b] } — "not the same business"
    def reject_merge
      keys = Array(params.require(:alias_keys)).map(&:to_s)
      return head(:unprocessable_content) unless keys.size == 2 && BusinessAlias.where(key: keys).count == 2

      Businesses::MergeSuggestions.reject(keys)
      head :no_content
    end
  end
end
