module Api::V1
  class TransactionsController < ApplicationController
    def index
      result = Transactions::Search.call(params.permit(:from, :to, :month, :monthly_statement_id, :bank, :category_id, :subcategory_id,
                                                       :transaction_type, :q, :unknown, :sort, :page, :per_page,
                                                       :business_id))

      render json: {
        transactions: result.transactions.map { |t| TransactionPresenter.new(t) },
        meta: {
          total_count: result.total_count,
          total_amount: result.total_amount,
          page: result.page,
          per_page: result.per_page,
          months: result.months,
          banks: result.banks,
          sort: result.sort,
          from: result.from&.iso8601,
          to: result.to&.iso8601,
          first_date: result.first_date&.iso8601,
          last_date: result.last_date&.iso8601
        }
      }
    end

    # Body: { transaction: { subcategory_id, transaction_type, keyword, apply_to_matching, reason } }
    def update
      result = Transactions::Recategorize.call(Transaction.find(params[:id]), **recategorize_params)

      if result.success?
        nudge = Rules::LocalSuggester.nudge_for(result.transaction) if result.transaction.categorized_by_manual? && !result.keyword
        render json: {
          transaction: TransactionPresenter.new(result.transaction.reload),
          keyword: result.keyword && KeywordPresenter.new(result.keyword),
          updated_count: result.updated_count,
          rule_nudge: nudge && RuleSuggestionPresenter.new(nudge, subcategories: Subcategory.includes(:category).index_by(&:id))
        }
      else
        render json: { errors: result.errors }, status: :unprocessable_content
      end
    end

    # POST /transactions/:id/unknown: "no idea" (stays in Outros, no more suggestions)
    def mark_unknown
      render_mark Transactions::MarkUnknown.call(Transaction.find(params[:id]))
    end

    # DELETE /transactions/:id/unknown
    def unmark_unknown
      render_mark Transactions::MarkUnknown.undo(Transaction.find(params[:id]))
    end

    # PATCH /transactions/:id/memo  Body: { memo } — the owner's "I remember: ..." (blank clears it)
    def memo
      transaction = Transaction.find(params[:id])
      transaction.update!(memo: params[:memo].to_s.strip.presence)
      render json: TransactionPresenter.new(transaction.reload)
    end

    private

    def render_mark(result)
      if result.success?
        render json: TransactionPresenter.new(result.transaction.reload)
      else
        render json: { errors: result.errors }, status: :unprocessable_content
      end
    end

    def recategorize_params
      params.require(:transaction)
            .permit(:subcategory_id, :transaction_type, :keyword, :apply_to_matching, :reason, :min_amount, :max_amount)
            .to_h
            .symbolize_keys
    end
  end
end
