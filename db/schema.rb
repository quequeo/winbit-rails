# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.0].define(version: 2026_12_26_120000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "activity_logs", force: :cascade do |t|
    t.string "user_id", null: false
    t.string "target_type", null: false
    t.string "target_id", null: false
    t.string "action", limit: 30, null: false
    t.jsonb "metadata", default: {}
    t.datetime "created_at", precision: nil, null: false
    t.index ["created_at"], name: "index_activity_logs_on_created_at"
    t.index ["target_type", "target_id"], name: "index_activity_logs_on_target"
    t.index ["target_type", "target_id"], name: "index_activity_logs_on_target_type_and_target_id"
    t.index ["user_id", "created_at"], name: "index_activity_logs_on_user_id_and_created_at"
  end

  create_table "app_settings", force: :cascade do |t|
    t.string "key", null: false
    t.text "value"
    t.string "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_app_settings_on_key", unique: true
  end

  create_table "daily_operating_results", id: :string, force: :cascade do |t|
    t.date "date", null: false
    t.decimal "percent", precision: 6, scale: 2, null: false
    t.string "applied_by_id", null: false
    t.datetime "applied_at", null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["applied_at"], name: "index_daily_operating_results_on_applied_at"
    t.index ["date"], name: "index_daily_operating_results_on_date", unique: true
  end

  create_table "deposit_options", id: :string, force: :cascade do |t|
    t.string "category", null: false
    t.string "label", null: false
    t.string "currency", null: false
    t.jsonb "details", default: {}, null: false
    t.boolean "active", default: true, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active", "position"], name: "index_deposit_options_on_active_and_position"
    t.index ["category"], name: "index_deposit_options_on_category"
    t.check_constraint "category::text = ANY (ARRAY['CASH_ARS'::character varying, 'CASH_USD'::character varying, 'BANK_ARS'::character varying, 'LEMON'::character varying, 'CRYPTO'::character varying, 'SWIFT'::character varying, 'CUSTOM'::character varying]::text[])", name: "deposit_options_category_check"
    t.check_constraint "currency::text = ANY (ARRAY['ARS'::character varying::text, 'USD'::character varying::text, 'USDT'::character varying::text, 'USDC'::character varying::text])", name: "deposit_options_currency_check"
  end

  create_table "investor_login_events", id: :string, force: :cascade do |t|
    t.string "investor_id"
    t.string "email", null: false
    t.string "action", null: false
    t.string "auth_method"
    t.boolean "success", default: false, null: false
    t.string "failure_reason"
    t.string "ip"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.index ["email", "created_at"], name: "index_investor_login_events_on_email_and_created_at"
    t.index ["investor_id", "created_at"], name: "index_investor_login_events_on_investor_id_and_created_at"
  end

  create_table "investor_monthly_annex_rows", force: :cascade do |t|
    t.string "investor_id", null: false
    t.date "month", null: false
    t.decimal "return_percent", precision: 10, scale: 4
    t.decimal "return_usd", precision: 15, scale: 2
    t.decimal "deposits", precision: 15, scale: 2, default: "0.0", null: false
    t.decimal "withdrawals", precision: 15, scale: 2, default: "0.0", null: false
    t.decimal "service_cost", precision: 15, scale: 2, default: "0.0", null: false
    t.decimal "portfolio_value", precision: 15, scale: 2
    t.boolean "opening_snapshot", default: false, null: false
    t.string "source", default: "spreadsheet", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "entry_row", default: false, null: false
    t.index ["investor_id", "month"], name: "index_investor_monthly_annex_rows_on_investor_id_and_month", unique: true
  end

  create_table "investor_monthly_report_pdfs", id: :string, force: :cascade do |t|
    t.string "investor_id", null: false
    t.string "month", null: false
    t.string "original_filename", null: false
    t.string "content_type", default: "application/pdf", null: false
    t.integer "byte_size", default: 0, null: false
    t.binary "pdf_data", null: false
    t.string "uploaded_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "data_signature"
    t.datetime "published_at"
    t.index ["investor_id", "month"], name: "index_investor_monthly_report_pdfs_on_investor_and_month", unique: true
    t.index ["month"], name: "index_investor_monthly_report_pdfs_on_month"
    t.check_constraint "month::text ~ '^[0-9]{4}-(0[1-9]|1[0-2])$'::text", name: "investor_monthly_report_pdfs_month_format"
  end

  create_table "investor_sessions", id: :string, force: :cascade do |t|
    t.string "investor_id", null: false
    t.string "token_digest", null: false
    t.string "auth_method", null: false
    t.string "ip"
    t.string "user_agent"
    t.datetime "last_used_at", null: false
    t.datetime "expires_at", null: false
    t.datetime "revoked_at"
    t.string "revoked_reason"
    t.datetime "unlocked_until"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["investor_id", "revoked_at"], name: "index_investor_sessions_on_investor_id_and_revoked_at"
    t.index ["token_digest"], name: "index_investor_sessions_on_token_digest", unique: true
  end

  create_table "investors", id: :string, force: :cascade do |t|
    t.string "email", null: false
    t.string "name", null: false
    t.string "status", default: "ACTIVE", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "trading_fee_frequency", default: "QUARTERLY", null: false
    t.string "password_digest"
    t.decimal "trading_fee_percentage", precision: 5, scale: 2, default: "30.0", null: false
    t.index ["email"], name: "index_investors_on_email", unique: true
    t.index ["trading_fee_frequency"], name: "index_investors_on_trading_fee_frequency"
    t.check_constraint "status::text = ANY (ARRAY['ACTIVE'::character varying::text, 'INACTIVE'::character varying::text])", name: "investors_status_check"
    t.check_constraint "trading_fee_frequency::text = ANY (ARRAY['MONTHLY'::character varying::text, 'QUARTERLY'::character varying::text, 'SEMESTRAL'::character varying::text, 'ANNUAL'::character varying::text])", name: "investors_trading_fee_frequency_check"
    t.check_constraint "trading_fee_percentage >= 0::numeric AND trading_fee_percentage <= 100::numeric", name: "investors_trading_fee_percentage_check"
  end

  create_table "legacy_public_api_calls", id: :string, force: :cascade do |t|
    t.date "day", null: false
    t.string "endpoint", null: false
    t.string "email", default: "", null: false
    t.integer "calls", default: 0, null: false
    t.string "last_ip"
    t.string "last_user_agent"
    t.datetime "last_called_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["day", "endpoint", "email"], name: "index_legacy_public_api_calls_unique_day", unique: true
  end

  create_table "operation_day_captures", id: :string, force: :cascade do |t|
    t.date "capture_date", null: false
    t.string "asset"
    t.string "result_label"
    t.string "original_filename", null: false
    t.string "content_type", default: "image/png", null: false
    t.integer "byte_size", default: 0, null: false
    t.binary "image_data", null: false
    t.string "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["capture_date"], name: "index_operation_day_captures_on_capture_date"
    t.index ["original_filename"], name: "index_operation_day_captures_on_original_filename", unique: true
  end

  create_table "payment_methods", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.string "kind", null: false
    t.boolean "active", default: true, null: false
    t.boolean "enabled_for_deposit", default: true, null: false
    t.boolean "enabled_for_withdrawal", default: true, null: false
    t.boolean "requires_network", default: false, null: false
    t.boolean "requires_lemontag", default: false, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active", "position"], name: "index_payment_methods_on_active_and_position"
    t.index ["code"], name: "index_payment_methods_on_code", unique: true
  end

  create_table "outgoing_emails", id: :string, force: :cascade do |t|
    t.string "investor_id", null: false
    t.string "request_id"
    t.string "kind", null: false
    t.string "to_email", null: false
    t.string "subject", null: false
    t.text "body_html", null: false
    t.text "body_text"
    t.string "status", default: "DRAFT", null: false
    t.text "error"
    t.datetime "sent_at"
    t.string "sent_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "scheduled_for"
    t.string "scheduled_by_id"
    t.index ["investor_id", "created_at"], name: "index_outgoing_emails_on_investor_id_and_created_at"
    t.index ["request_id"], name: "index_outgoing_emails_on_request_id"
    t.index ["status", "scheduled_for"], name: "index_outgoing_emails_on_status_and_scheduled_for"
    t.index ["status"], name: "index_outgoing_emails_on_status"
  end

  create_table "portfolio_histories", id: :string, force: :cascade do |t|
    t.string "investor_id", null: false
    t.datetime "date", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.string "event", null: false
    t.decimal "amount", precision: 15, scale: 2, default: "0.0", null: false
    t.decimal "previous_balance", precision: 15, scale: 2, default: "0.0", null: false
    t.decimal "new_balance", precision: 15, scale: 2, default: "0.0", null: false
    t.string "status", default: "COMPLETED", null: false
    t.datetime "created_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.string "operation_number"
    t.index ["investor_id", "date"], name: "index_portfolio_histories_on_investor_id_and_date"
    t.index ["operation_number"], name: "index_portfolio_histories_on_operation_number"
    t.check_constraint "status::text = ANY (ARRAY['PENDING'::character varying::text, 'COMPLETED'::character varying::text, 'REJECTED'::character varying::text])", name: "portfolio_histories_status_check"
  end

  create_table "portfolios", id: :string, force: :cascade do |t|
    t.string "investor_id", null: false
    t.decimal "current_balance", precision: 15, scale: 2, default: "0.0", null: false
    t.decimal "total_invested", precision: 15, scale: 2, default: "0.0", null: false
    t.decimal "accumulated_return_usd", precision: 15, scale: 2, default: "0.0", null: false
    t.decimal "accumulated_return_percent", precision: 10, scale: 4, default: "0.0", null: false
    t.decimal "annual_return_usd", precision: 15, scale: 2, default: "0.0", null: false
    t.decimal "annual_return_percent", precision: 10, scale: 4, default: "0.0", null: false
    t.decimal "strategy_return_all_usd", precision: 15, scale: 2
    t.decimal "strategy_return_all_percent", precision: 10, scale: 4
    t.decimal "strategy_return_ytd_usd", precision: 15, scale: 2
    t.decimal "strategy_return_ytd_percent", precision: 10, scale: 4
    t.decimal "genesis_vpcust_usd", precision: 15, scale: 2
    t.datetime "genesis_fee_basis_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["investor_id"], name: "index_portfolios_on_investor_id", unique: true
  end

  create_table "push_subscriptions", id: :string, force: :cascade do |t|
    t.string "investor_id", null: false
    t.text "endpoint", null: false
    t.string "p256dh", null: false
    t.string "auth", null: false
    t.string "user_agent"
    t.datetime "last_sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["investor_id"], name: "index_push_subscriptions_on_investor_id"
  end

  create_table "request_receipt_pdfs", id: :string, force: :cascade do |t|
    t.string "request_id", null: false
    t.string "original_filename", null: false
    t.string "content_type", default: "application/pdf", null: false
    t.integer "byte_size", default: 0, null: false
    t.binary "pdf_data", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["request_id"], name: "index_request_receipt_pdfs_on_request_id", unique: true
  end

  create_table "requests", id: :string, force: :cascade do |t|
    t.string "investor_id", null: false
    t.string "request_type", null: false
    t.decimal "amount", precision: 15, scale: 2, null: false
    t.string "method", null: false
    t.string "status", default: "PENDING", null: false
    t.string "lemontag"
    t.string "transaction_hash"
    t.string "network"
    t.string "wallet_address"
    t.text "notes"
    t.datetime "requested_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.datetime "processed_at"
    t.string "attachment_url"
    t.datetime "reversed_at"
    t.string "reversed_by_id"
    t.string "operation_number"
    t.string "asset"
    t.datetime "cancelled_at"
    t.index ["investor_id", "status"], name: "index_requests_on_investor_id_and_status"
    t.index ["operation_number"], name: "index_requests_on_operation_number", unique: true
    t.index ["reversed_by_id"], name: "index_requests_on_reversed_by_id"
    t.index ["status", "requested_at"], name: "index_requests_on_status_and_requested_at"
    t.check_constraint "asset IS NULL OR (asset::text = ANY (ARRAY['USDT'::character varying, 'USDC'::character varying, 'USD'::character varying]::text[]))", name: "requests_asset_check"
    t.check_constraint "network IS NULL OR (network::text = ANY (ARRAY['TRC20'::character varying::text, 'BEP20'::character varying::text, 'ERC20'::character varying::text, 'POLYGON'::character varying::text]))", name: "requests_network_check"
    t.check_constraint "request_type::text = ANY (ARRAY['DEPOSIT'::character varying::text, 'WITHDRAWAL'::character varying::text])", name: "requests_type_check"
    t.check_constraint "status::text = ANY (ARRAY['PENDING'::character varying::text, 'APPROVED'::character varying::text, 'REJECTED'::character varying::text, 'REVERSED'::character varying::text, 'CANCELLED'::character varying::text])", name: "requests_status_check"
  end

  create_table "scheduled_campaign_emails", id: :string, force: :cascade do |t|
    t.string "month", null: false
    t.string "subject", null: false
    t.text "body", null: false
    t.datetime "scheduled_for", null: false
    t.string "status", default: "SCHEDULED", null: false
    t.jsonb "investor_ids"
    t.boolean "app_button", default: false, null: false
    t.string "scheduled_by_id"
    t.datetime "sent_at"
    t.integer "queued_count"
    t.integer "skipped_count"
    t.integer "failure_count"
    t.text "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["status", "scheduled_for"], name: "index_scheduled_campaign_emails_on_status_and_scheduled_for"
  end

  create_table "scheduled_monthly_report_emails", id: :string, force: :cascade do |t|
    t.string "month", null: false
    t.string "subject", null: false
    t.text "body", null: false
    t.datetime "scheduled_for", null: false
    t.string "status", default: "SCHEDULED", null: false
    t.string "scheduled_by_id"
    t.datetime "sent_at"
    t.integer "queued_count"
    t.integer "skipped_count"
    t.integer "failure_count"
    t.text "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["month"], name: "index_scheduled_monthly_report_emails_on_month"
    t.index ["status", "scheduled_for"], name: "idx_on_status_scheduled_for_9000e54ed3"
  end

  create_table "strategy_operations", id: :string, force: :cascade do |t|
    t.date "operation_date", null: false
    t.string "asset", null: false
    t.string "timeframe"
    t.string "direction"
    t.string "result_label"
    t.decimal "result_usd", precision: 12, scale: 2
    t.decimal "ratio", precision: 8, scale: 4
    t.string "opened_at"
    t.string "closed_at"
    t.text "notes"
    t.string "source", default: "manual", null: false
    t.string "created_by_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["operation_date", "asset"], name: "index_strategy_operations_on_operation_date_and_asset"
    t.index ["operation_date"], name: "index_strategy_operations_on_operation_date"
  end

  create_table "trading_fees", id: :string, force: :cascade do |t|
    t.string "investor_id", null: false
    t.string "applied_by_id", null: false
    t.date "period_start", null: false
    t.date "period_end", null: false
    t.decimal "profit_amount", precision: 15, scale: 2, null: false
    t.decimal "fee_percentage", precision: 5, scale: 2, null: false
    t.decimal "fee_amount", precision: 15, scale: 2, null: false
    t.text "notes"
    t.datetime "applied_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "voided_at"
    t.string "voided_by_id"
    t.string "source", default: "PERIODIC", null: false
    t.decimal "withdrawal_amount", precision: 15, scale: 2
    t.string "withdrawal_request_id"
    t.index ["applied_at"], name: "index_trading_fees_on_applied_at"
    t.index ["applied_by_id"], name: "index_trading_fees_on_applied_by_id"
    t.index ["investor_id", "period_start", "period_end"], name: "index_trading_fees_on_investor_and_period"
    t.index ["investor_id"], name: "index_trading_fees_on_investor_id"
    t.index ["source"], name: "index_trading_fees_on_source"
    t.index ["voided_at"], name: "index_trading_fees_on_voided_at"
    t.index ["voided_by_id"], name: "index_trading_fees_on_voided_by_id"
    t.index ["withdrawal_request_id"], name: "index_trading_fees_on_withdrawal_request_id"
    t.check_constraint "source::text = ANY (ARRAY['PERIODIC'::character varying::text, 'WITHDRAWAL'::character varying::text])", name: "trading_fees_source_check"
  end

  create_table "users", id: :string, force: :cascade do |t|
    t.string "email", null: false
    t.string "name"
    t.string "role", default: "ADMIN", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.string "provider"
    t.string "uid"
    t.boolean "notify_deposit_created", default: true, null: false
    t.boolean "notify_withdrawal_created", default: true, null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["provider", "uid"], name: "index_users_on_provider_and_uid", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.check_constraint "role::text = ANY (ARRAY['ADMIN'::character varying::text, 'SUPERADMIN'::character varying::text])", name: "users_role_check"
  end

  create_table "wallets", id: :string, force: :cascade do |t|
    t.string "asset", null: false
    t.string "network", null: false
    t.string "address", null: false
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["asset", "network"], name: "index_wallets_on_asset_and_network", unique: true
    t.check_constraint "asset::text = ANY (ARRAY['USDT'::character varying::text, 'USDC'::character varying::text])", name: "wallets_asset_check"
    t.check_constraint "network::text = ANY (ARRAY['TRC20'::character varying::text, 'BEP20'::character varying::text, 'ERC20'::character varying::text, 'POLYGON'::character varying::text])", name: "wallets_network_check"
  end

  add_foreign_key "activity_logs", "users"
  add_foreign_key "daily_operating_results", "users", column: "applied_by_id"
  add_foreign_key "investor_login_events", "investors", on_delete: :nullify
  add_foreign_key "investor_monthly_annex_rows", "investors"
  add_foreign_key "investor_monthly_report_pdfs", "investors"
  add_foreign_key "investor_monthly_report_pdfs", "users", column: "uploaded_by_id"
  add_foreign_key "investor_sessions", "investors", on_delete: :cascade
  add_foreign_key "operation_day_captures", "users", column: "created_by_id"
  add_foreign_key "outgoing_emails", "investors"
  add_foreign_key "outgoing_emails", "requests", on_delete: :cascade
  add_foreign_key "outgoing_emails", "users", column: "scheduled_by_id"
  add_foreign_key "outgoing_emails", "users", column: "sent_by_id"
  add_foreign_key "portfolio_histories", "investors"
  add_foreign_key "portfolios", "investors"
  add_foreign_key "push_subscriptions", "investors"
  add_foreign_key "request_receipt_pdfs", "requests", on_delete: :cascade
  add_foreign_key "requests", "investors"
  add_foreign_key "requests", "users", column: "reversed_by_id"
  add_foreign_key "scheduled_campaign_emails", "users", column: "scheduled_by_id"
  add_foreign_key "scheduled_monthly_report_emails", "users", column: "scheduled_by_id"
  add_foreign_key "strategy_operations", "users", column: "created_by_id"
  add_foreign_key "trading_fees", "investors"
  add_foreign_key "trading_fees", "requests", column: "withdrawal_request_id"
  add_foreign_key "trading_fees", "users", column: "applied_by_id"
  add_foreign_key "trading_fees", "users", column: "voided_by_id"
end
