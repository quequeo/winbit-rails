Rails.application.routes.draw do
  devise_for :users, controllers: {
    omniauth_callbacks: 'users/omniauth_callbacks',
    sessions: 'users/sessions'
  }

  namespace :api do
    namespace :public do
      post 'auth/login', to: 'auth#login', format: false
      post 'auth/change_password', to: 'auth#change_password', format: false
      post 'auth/google', to: 'auth#google', format: false
      post 'auth/logout', to: 'auth#logout', format: false
      post 'auth/password_reset', to: 'auth#password_reset', format: false
      post 'auth/password_reset/confirm', to: 'auth#password_reset_confirm', format: false

      # Con llave de sesión: el inversor sale de la llave, no del mail.
      get 'investor/me/history', to: 'investors#history', format: false
      get 'investor/me/withdrawal_fee_preview', to: 'investors#withdrawal_fee_preview', format: false
      get 'investor/me/monthly_report', to: 'monthly_report_pdfs#show', format: false
      get 'investor/me', to: 'investors#show', format: false

      get 'investor/*email/history', to: 'investors#history', format: false
      get 'investor/*email/withdrawal_fee_preview', to: 'investors#withdrawal_fee_preview', format: false
      get 'investor/*email/monthly_report', to: 'monthly_report_pdfs#show', format: false
      get 'investor/*email', to: 'investors#show', format: false
      get 'wallets', to: 'wallets#index', format: false
      get 'deposit_options', to: 'deposit_options#index', format: false
      get 'payment_methods', to: 'payment_methods#index', format: false
      post 'requests', to: 'requests#create', format: false
      post 'requests/:id/cancel', to: 'requests#cancel', format: false
      get 'strategy_operations', to: 'strategy_operations#index', format: false
      get 'push/config', to: 'push_subscriptions#config_info', format: false
      post 'push/subscriptions', to: 'push_subscriptions#create', format: false
      delete 'push/subscriptions', to: 'push_subscriptions#destroy', format: false

      scope :v1 do
        post 'auth/login', to: 'auth#login', format: false
        post 'auth/change_password', to: 'auth#change_password', format: false
        post 'auth/google', to: 'auth#google', format: false
        post 'auth/logout', to: 'auth#logout', format: false
        post 'auth/password_reset', to: 'auth#password_reset', format: false
        post 'auth/password_reset/confirm', to: 'auth#password_reset_confirm', format: false

        # Con llave de sesión: el inversor sale de la llave, no del mail.
        get 'investor/me/history', to: 'investors#history', format: false
        get 'investor/me/withdrawal_fee_preview', to: 'investors#withdrawal_fee_preview', format: false
        get 'investor/me/monthly_report', to: 'monthly_report_pdfs#show', format: false
        get 'investor/me', to: 'investors#show', format: false

        get 'investor/*email/history', to: 'investors#history', format: false
        get 'investor/*email/withdrawal_fee_preview', to: 'investors#withdrawal_fee_preview', format: false
        get 'investor/*email/monthly_report', to: 'monthly_report_pdfs#show', format: false
        get 'investor/*email', to: 'investors#show', format: false
        get 'wallets', to: 'wallets#index', format: false
        get 'deposit_options', to: 'deposit_options#index', format: false
        get 'payment_methods', to: 'payment_methods#index', format: false
        post 'requests', to: 'requests#create', format: false
        post 'requests/:id/cancel', to: 'requests#cancel', format: false
        get 'strategy_operations', to: 'strategy_operations#index', format: false
        get 'push/config', to: 'push_subscriptions#config_info', format: false
        post 'push/subscriptions', to: 'push_subscriptions#create', format: false
        delete 'push/subscriptions', to: 'push_subscriptions#destroy', format: false
      end
    end

    namespace :admin do
      post 'auth/login', to: 'auth#login', format: false
      get 'session', to: 'session#show', format: false
      get 'dashboard', to: 'dashboard#show', format: false
      get 'referral_commissions', to: 'referral_commissions#index', format: false

      resources :investors, only: [:index, :show, :create, :update, :destroy], format: false do
        post 'toggle_status', on: :member
        post 'revoke_sessions', on: :member
        post 'referral_commissions', on: :member
        get 'monthly_report', on: :member, to: 'investor_monthly_reports#show'
      end

      get 'requests', to: 'requests_list#index', format: false
      post 'requests', to: 'requests#create', format: false
      patch 'requests/:id', to: 'requests#update', format: false
      delete 'requests/:id', to: 'requests#destroy', format: false
      post 'requests/:id/approve', to: 'requests#approve', format: false
      post 'requests/:id/reject', to: 'requests#reject', format: false
      get 'requests/:id/receipt', to: 'request_receipts#show', format: false
      get 'outgoing_emails', to: 'outgoing_emails#index', format: false
      get 'outgoing_emails/:id', to: 'outgoing_emails#show', format: false
      post 'outgoing_emails/:id/send', to: 'outgoing_emails#deliver', format: false
      post 'outgoing_emails/:id/discard', to: 'outgoing_emails#discard', format: false
      post 'outgoing_emails/:id/schedule', to: 'outgoing_emails#schedule', format: false
      post 'outgoing_emails/:id/unschedule', to: 'outgoing_emails#unschedule', format: false
      post 'outgoing_emails/:id/regenerate', to: 'outgoing_emails#regenerate', format: false
      post 'requests/:id/reset_approval_to_pending', to: 'requests#reset_approval_to_pending', format: false
      resources :admins, only: [:index, :create, :update, :destroy], format: false

      resources :deposit_options, only: [:index, :create, :update, :destroy], format: false do
        post 'toggle_active', on: :member
      end

      get 'settings', to: 'settings#index', format: false

      get 'app_security', to: 'app_security#show', format: false
      patch 'settings', to: 'settings#update', format: false

      get 'activity_logs', to: 'activity_logs#index', format: false

      get 'daily_operating_results', to: 'daily_operating_results#index', format: false
      get 'daily_operating_results/preview', to: 'daily_operating_results#preview', format: false
      get 'daily_operating_results/monthly_summary', to: 'daily_operating_results#monthly_summary', format: false
      get 'daily_operating_results/series', to: 'daily_operating_results#series', format: false
      get 'daily_operating_results/by_month', to: 'daily_operating_results#by_month', format: false
      post 'daily_operating_results', to: 'daily_operating_results#create', format: false
      patch 'daily_operating_results/:id', to: 'daily_operating_results#update', format: false
      get 'daily_operating_results/:id/edit_preview', to: 'daily_operating_results#edit_preview', format: false

      get 'strategy_operations', to: 'strategy_operations#index', format: false
      post 'strategy_operations', to: 'strategy_operations#create', format: false
      patch 'strategy_operations/:id', to: 'strategy_operations#update', format: false
      patch 'strategy_operations/:id/notes', to: 'strategy_operations#update_notes', format: false
      delete 'strategy_operations/:id', to: 'strategy_operations#destroy', format: false

      get 'operation_day_captures', to: 'operation_day_captures#index', format: false
      post 'operation_day_captures', to: 'operation_day_captures#create', format: false
      get 'operation_day_captures/:id', to: 'operation_day_captures#show', format: false
      get 'operation_day_captures/:id/image', to: 'operation_day_captures#image', format: false

      get 'trading_fees', to: 'trading_fees#index', format: false
      post 'trading_fees', to: 'trading_fees#create', format: false
      patch 'trading_fees/:id', to: 'trading_fees#update', format: false
      delete 'trading_fees/:id', to: 'trading_fees#destroy', format: false
      get 'trading_fees/calculate', to: 'trading_fees#calculate', format: false
      get 'trading_fees/investors_summary', to: 'trading_fees#investors_summary', format: false

      get 'email_campaigns/preview', to: 'email_campaigns#preview', format: false
      post 'email_campaigns/send_one', to: 'email_campaigns#send_one', format: false
      post 'email_campaigns/send_mass', to: 'email_campaigns#send_mass', format: false
      get 'email_campaigns/schedules', to: 'email_campaigns#schedules', format: false
      post 'email_campaigns/schedule', to: 'email_campaigns#schedule', format: false
      post 'email_campaigns/schedules/:id/cancel', to: 'email_campaigns#cancel_schedule', format: false

      get 'monthly_report_pdfs', to: 'investor_monthly_report_pdfs#index', format: false
      post 'monthly_report_pdfs/bulk', to: 'investor_monthly_report_pdfs#bulk', format: false
      post 'monthly_report_pdfs/generate', to: 'investor_monthly_report_pdfs#generate', format: false
      get 'monthly_report_pdfs/preview', to: 'investor_monthly_report_pdfs#preview', format: false
      post 'monthly_report_pdfs/zip', to: 'investor_monthly_report_pdfs#zip', format: false
      get 'monthly_report_pdfs/:id/file', to: 'investor_monthly_report_pdfs#file', format: false
      delete 'monthly_report_pdfs/:id', to: 'investor_monthly_report_pdfs#destroy', format: false

      get 'monthly_report_emails/preview', to: 'monthly_report_emails#preview', format: false
      post 'monthly_report_emails/send_one', to: 'monthly_report_emails#send_one', format: false
      post 'monthly_report_emails/send_mass', to: 'monthly_report_emails#send_mass', format: false
      get 'monthly_report_emails/schedules', to: 'monthly_report_emails#schedules', format: false
      post 'monthly_report_emails/schedule', to: 'monthly_report_emails#schedule', format: false
      post 'monthly_report_emails/schedules/:id/cancel', to: 'monthly_report_emails#cancel_schedule', format: false

      scope :v1 do
        post 'auth/login', to: 'auth#login', format: false
        get 'session', to: 'session#show', format: false
        get 'dashboard', to: 'dashboard#show', format: false
        get 'referral_commissions', to: 'referral_commissions#index', format: false

        resources :investors, only: [:index, :show, :create, :update, :destroy], format: false do
          post 'toggle_status', on: :member
          post 'revoke_sessions', on: :member
          post 'referral_commissions', on: :member
          get 'monthly_report', on: :member, to: 'investor_monthly_reports#show'
        end

        get 'requests', to: 'requests_list#index', format: false
        post 'requests', to: 'requests#create', format: false
        patch 'requests/:id', to: 'requests#update', format: false
        delete 'requests/:id', to: 'requests#destroy', format: false
        post 'requests/:id/approve', to: 'requests#approve', format: false
        post 'requests/:id/reject', to: 'requests#reject', format: false
        get 'requests/:id/receipt', to: 'request_receipts#show', format: false
        get 'outgoing_emails', to: 'outgoing_emails#index', format: false
        get 'outgoing_emails/:id', to: 'outgoing_emails#show', format: false
        post 'outgoing_emails/:id/send', to: 'outgoing_emails#deliver', format: false
        post 'outgoing_emails/:id/discard', to: 'outgoing_emails#discard', format: false
        post 'outgoing_emails/:id/schedule', to: 'outgoing_emails#schedule', format: false
        post 'outgoing_emails/:id/unschedule', to: 'outgoing_emails#unschedule', format: false
        post 'outgoing_emails/:id/regenerate', to: 'outgoing_emails#regenerate', format: false
        post 'requests/:id/reset_approval_to_pending', to: 'requests#reset_approval_to_pending', format: false
        resources :admins, only: [:index, :create, :update, :destroy], format: false

        resources :deposit_options, only: [:index, :create, :update, :destroy], format: false do
          post 'toggle_active', on: :member
        end

        get 'settings', to: 'settings#index', format: false

        get 'app_security', to: 'app_security#show', format: false
        patch 'settings', to: 'settings#update', format: false

        get 'activity_logs', to: 'activity_logs#index', format: false

        get 'daily_operating_results', to: 'daily_operating_results#index', format: false
        get 'daily_operating_results/preview', to: 'daily_operating_results#preview', format: false
        get 'daily_operating_results/monthly_summary', to: 'daily_operating_results#monthly_summary', format: false
        get 'daily_operating_results/series', to: 'daily_operating_results#series', format: false
        get 'daily_operating_results/by_month', to: 'daily_operating_results#by_month', format: false
        post 'daily_operating_results', to: 'daily_operating_results#create', format: false
      patch 'daily_operating_results/:id', to: 'daily_operating_results#update', format: false
      get 'daily_operating_results/:id/edit_preview', to: 'daily_operating_results#edit_preview', format: false

        get 'strategy_operations', to: 'strategy_operations#index', format: false
        post 'strategy_operations', to: 'strategy_operations#create', format: false
        patch 'strategy_operations/:id', to: 'strategy_operations#update', format: false
        patch 'strategy_operations/:id/notes', to: 'strategy_operations#update_notes', format: false
        delete 'strategy_operations/:id', to: 'strategy_operations#destroy', format: false

        get 'operation_day_captures', to: 'operation_day_captures#index', format: false
        post 'operation_day_captures', to: 'operation_day_captures#create', format: false
        get 'operation_day_captures/:id', to: 'operation_day_captures#show', format: false
        get 'operation_day_captures/:id/image', to: 'operation_day_captures#image', format: false

        get 'trading_fees', to: 'trading_fees#index', format: false
        post 'trading_fees', to: 'trading_fees#create', format: false
        patch 'trading_fees/:id', to: 'trading_fees#update', format: false
        delete 'trading_fees/:id', to: 'trading_fees#destroy', format: false
        get 'trading_fees/calculate', to: 'trading_fees#calculate', format: false
        get 'trading_fees/investors_summary', to: 'trading_fees#investors_summary', format: false

        get 'email_campaigns/preview', to: 'email_campaigns#preview', format: false
        post 'email_campaigns/send_one', to: 'email_campaigns#send_one', format: false
        post 'email_campaigns/send_mass', to: 'email_campaigns#send_mass', format: false
        get 'email_campaigns/schedules', to: 'email_campaigns#schedules', format: false
        post 'email_campaigns/schedule', to: 'email_campaigns#schedule', format: false
        post 'email_campaigns/schedules/:id/cancel', to: 'email_campaigns#cancel_schedule', format: false

        get 'monthly_report_pdfs', to: 'investor_monthly_report_pdfs#index', format: false
        post 'monthly_report_pdfs/bulk', to: 'investor_monthly_report_pdfs#bulk', format: false
        post 'monthly_report_pdfs/generate', to: 'investor_monthly_report_pdfs#generate', format: false
        get 'monthly_report_pdfs/preview', to: 'investor_monthly_report_pdfs#preview', format: false
        post 'monthly_report_pdfs/zip', to: 'investor_monthly_report_pdfs#zip', format: false
        get 'monthly_report_pdfs/:id/file', to: 'investor_monthly_report_pdfs#file', format: false
        delete 'monthly_report_pdfs/:id', to: 'investor_monthly_report_pdfs#destroy', format: false

        get 'monthly_report_emails/preview', to: 'monthly_report_emails#preview', format: false
        post 'monthly_report_emails/send_one', to: 'monthly_report_emails#send_one', format: false
        post 'monthly_report_emails/send_mass', to: 'monthly_report_emails#send_mass', format: false
        get 'monthly_report_emails/schedules', to: 'monthly_report_emails#schedules', format: false
        post 'monthly_report_emails/schedule', to: 'monthly_report_emails#schedule', format: false
        post 'monthly_report_emails/schedules/:id/cancel', to: 'monthly_report_emails#cancel_schedule', format: false
      end
    end
  end

  # Serve the Vite SPA (built into /public) from Rails in production.
  root to: 'spa#index'
  get '*path', to: 'spa#index', constraints: lambda { |req|
    !req.path.start_with?('/api') &&
      !req.path.start_with?('/users') &&
      !req.path.start_with?('/rails') &&
      !req.path.start_with?('/assets')
  }
end
