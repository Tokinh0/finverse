module Api::V1
  class BusinessAliasesController < ApplicationController
    # POST /business_aliases/:id/split — this name is another business: moves it, with its
    # transactions, into a new one. 422 when it is the business's only alias.
    def split
      business_alias = BusinessAlias.find(params[:id])
      return render(json: { errors: { base: [ I18n.t("businesses.errors.last_alias") ] } }, status: :unprocessable_content) if business_alias.business.aliases.count < 2

      created = Businesses::Split.call(business_alias)
      render json: BusinessPresenter.new(created.reload, overview: Businesses::Overview.call(created)), status: :created
    end
  end
end
