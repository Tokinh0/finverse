Rails.application.routes.draw do
  namespace :api do
    namespace :v1 do
      resources :profiles, only: %i[index create]
      resource :profile, only: %i[show update], controller: "current_profile"
      resource :session, only: %i[show create destroy]
      resources :assets
      resources :transactions, only: %i[index update] do
        member do
          post :unknown, action: :mark_unknown
          delete :unknown, action: :unmark_unknown
          patch :memo
        end
      end
      resources :businesses, only: %i[index show update] do
        collection do
          get :merge_suggestions
          post :reject_merge
        end
        member do
          post :merge
        end
      end
      resources :business_aliases, only: [] do
        member do
          post :split
        end
      end
      resources :alerts, only: :index do
        collection do
          post :dismiss
          delete :dismiss, action: :restore
        end
      end
      get "keywords/health", to: "keyword_health#index"
      resources :keywords
      resources :monthly_statements, only: %i[index show create destroy]
      resources :subcategories
      resources :categories
      namespace :reports do
        get :monthly_by_category
        get :monthly_by_subcategory
        get :financial_health
        get :categorization_progress
      end
      get :portfolio_dashboard, to: "portfolio_dashboard#index"
      resource :market, only: :show, controller: "market"
      namespace :market do
        resources :assets, only: :index do
          collection { post :apply }
        end
      end
      get "suggestions/summary", to: "suggestions#summary"
      resources :suggestion_runs, only: %i[index create]
      resources :rule_suggestions, only: :index do
        member do
          post :accept
          post :reject
        end
      end
      resources :category_suggestions, only: :index do
        member do
          post :accept
          post :reject
          post :dont_know
        end
        collection { post :bulk_accept }
      end
      namespace :settings do
        resource :claude, only: %i[show update destroy], controller: "claude"
        resource :preferences, only: %i[show update]
        resource :market, only: %i[show update destroy], controller: "market"
      end
    end
  end
end
