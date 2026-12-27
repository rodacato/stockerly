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

ActiveRecord::Schema[8.1].define(version: 2026_12_27_030000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "alert_events", force: :cascade do |t|
    t.bigint "alert_rule_id"
    t.string "asset_symbol", null: false
    t.datetime "created_at", null: false
    t.integer "event_status", default: 0, null: false
    t.string "message", null: false
    t.datetime "triggered_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["alert_rule_id"], name: "index_alert_events_on_alert_rule_id"
    t.index ["event_status"], name: "index_alert_events_on_event_status"
    t.index ["user_id", "triggered_at"], name: "index_alert_events_on_user_id_and_triggered_at"
    t.index ["user_id"], name: "index_alert_events_on_user_id"
  end

  create_table "alert_preferences", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "email_digest", default: true, null: false
    t.boolean "push", default: false, null: false
    t.datetime "updated_at", null: false
    t.boolean "urgent_email", default: false, null: false
    t.bigint "user_id", null: false
    t.boolean "daily_push", default: false, null: false
    t.date "brief_sent_on"
    t.index ["user_id"], name: "index_alert_preferences_on_user_id", unique: true
  end

  create_table "alert_rules", force: :cascade do |t|
    t.string "asset_symbol"
    t.integer "condition", null: false
    t.integer "cooldown_minutes", default: 60
    t.datetime "created_at", null: false
    t.datetime "last_triggered_at"
    t.integer "status", default: 0, null: false
    t.decimal "threshold_value", precision: 15, scale: 4
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.integer "window_days"
    t.index ["asset_symbol"], name: "index_alert_rules_on_asset_symbol"
    t.index ["user_id", "status"], name: "index_alert_rules_on_user_id_and_status"
    t.index ["user_id"], name: "index_alert_rules_on_user_id"
  end

  create_table "app_opens", force: :cascade do |t|
    t.date "day", null: false
    t.string "path", null: false
    t.integer "count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["day", "path"], name: "index_app_opens_on_day_and_path", unique: true
  end

  create_table "asset_fundamentals", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.datetime "calculated_at"
    t.datetime "created_at", null: false
    t.jsonb "metrics", default: {}, null: false
    t.string "period_label", null: false
    t.string "source"
    t.datetime "updated_at", null: false
    t.index ["asset_id", "period_label"], name: "index_asset_fundamentals_on_asset_id_and_period_label", unique: true
    t.index ["asset_id"], name: "index_asset_fundamentals_on_asset_id"
  end

  create_table "asset_price_histories", force: :cascade do |t|
    t.datetime "as_of"
    t.bigint "asset_id", null: false
    t.decimal "close", precision: 15, scale: 4, null: false
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.datetime "fetched_at"
    t.decimal "high", precision: 15, scale: 4
    t.string "interval", default: "1d", null: false
    t.decimal "low", precision: 15, scale: 4
    t.decimal "open", precision: 15, scale: 4
    t.string "source", null: false
    t.string "status", default: "confirmed", null: false
    t.datetime "updated_at", null: false
    t.bigint "volume"
    t.index ["asset_id", "date", "interval"], name: "index_asset_price_histories_on_asset_id_and_date_and_interval", unique: true
    t.index ["asset_id"], name: "index_asset_price_histories_on_asset_id"
    t.index ["date"], name: "index_asset_price_histories_on_date"
  end

  create_table "asset_risks", force: :cascade do |t|
    t.bigint "company_report_id", null: false
    t.string "title", null: false
    t.string "summary", null: false
    t.text "quote", null: false
    t.boolean "fresh", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["company_report_id"], name: "index_asset_risks_on_company_report_id"
  end

  create_table "assets", force: :cascade do |t|
    t.integer "asset_type", default: 0, null: false
    t.string "country", limit: 2
    t.datetime "created_at", null: false
    t.string "currency", limit: 3, default: "USD", null: false
    t.decimal "current_price", precision: 15, scale: 4
    t.string "data_source"
    t.decimal "div_yield", precision: 8, scale: 4
    t.string "exchange"
    t.decimal "face_value", precision: 15, scale: 2
    t.string "former_symbols", default: [], null: false, array: true
    t.datetime "fundamentals_synced_at"
    t.text "last_sync_error"
    t.datetime "last_synced_at"
    t.string "logo_url"
    t.decimal "market_cap", precision: 20, scale: 2
    t.date "maturity_date"
    t.string "name", null: false
    t.decimal "pe_ratio", precision: 10, scale: 4
    t.datetime "price_updated_at"
    t.jsonb "provider_symbols", default: {}, null: false
    t.string "sector"
    t.bigint "shares_outstanding"
    t.string "symbol", null: false
    t.integer "sync_status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "volume"
    t.decimal "yield_rate", precision: 8, scale: 4
    t.index ["asset_type", "sector"], name: "index_assets_on_asset_type_and_sector"
    t.index ["asset_type"], name: "index_assets_on_asset_type"
    t.index ["country", "asset_type"], name: "index_assets_on_country_and_asset_type"
    t.index ["country"], name: "index_assets_on_country"
    t.index ["exchange"], name: "index_assets_on_exchange"
    t.index ["former_symbols"], name: "index_assets_on_former_symbols", using: :gin
    t.index ["sector"], name: "index_assets_on_sector"
    t.index ["symbol"], name: "index_assets_on_symbol", unique: true
    t.index ["sync_status"], name: "index_assets_on_sync_status"
  end

  create_table "assistant_conversations", force: :cascade do |t|
    t.string "token", null: false
    t.string "symbol"
    t.string "screen", default: "hoy", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token"], name: "index_assistant_conversations_on_token", unique: true
  end

  create_table "assistant_messages", force: :cascade do |t|
    t.bigint "assistant_conversation_id", null: false
    t.string "question", null: false
    t.jsonb "cards", default: [], null: false
    t.text "answer"
    t.string "status", default: "pending", null: false
    t.string "failure_tag"
    t.string "model"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assistant_conversation_id"], name: "index_assistant_messages_on_assistant_conversation_id"
  end

  create_table "audit_logs", force: :cascade do |t|
    t.string "action", null: false
    t.bigint "auditable_id"
    t.string "auditable_type"
    t.jsonb "changes_data", default: {}, null: false
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["action"], name: "index_audit_logs_on_action"
    t.index ["auditable_type", "auditable_id"], name: "index_audit_logs_on_auditable"
    t.index ["created_at"], name: "index_audit_logs_on_created_at"
    t.index ["user_id", "created_at"], name: "index_audit_logs_on_user_id_and_created_at"
  end

  create_table "cetes_rate_histories", force: :cascade do |t|
    t.date "auction_date", null: false
    t.datetime "created_at", null: false
    t.string "source", default: "banxico", null: false
    t.string "term", null: false
    t.datetime "updated_at", null: false
    t.decimal "yield_rate", precision: 8, scale: 4, null: false
    t.index ["auction_date"], name: "index_cetes_rate_histories_on_auction_date"
    t.index ["term", "auction_date"], name: "index_cetes_rate_histories_on_term_and_date", unique: true
  end

  create_table "company_reports", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.string "form", null: false
    t.string "accession", null: false
    t.string "url", null: false
    t.date "filed_on", null: false
    t.text "risk_text", default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id", "accession"], name: "index_company_reports_on_asset_id_and_accession", unique: true
    t.index ["asset_id"], name: "index_company_reports_on_asset_id"
  end

  create_table "decisions", force: :cascade do |t|
    t.bigint "portfolio_id", null: false
    t.bigint "asset_id", null: false
    t.bigint "replaces_id"
    t.string "kind", null: false
    t.text "reason"
    t.text "exit_note"
    t.string "exit_side"
    t.decimal "exit_price", precision: 15, scale: 4
    t.decimal "price", precision: 15, scale: 4
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "part"
    t.decimal "amount", precision: 15, scale: 2
    t.date "wait_until"
    t.datetime "settled_at"
    t.jsonb "released_exits", default: [], null: false
    t.uuid "purchase_key"
    t.datetime "reviewed_at"
    t.index ["asset_id"], name: "index_decisions_on_asset_id"
    t.index ["portfolio_id", "asset_id", "created_at"], name: "index_decisions_on_portfolio_id_and_asset_id_and_created_at"
    t.index ["portfolio_id"], name: "index_decisions_on_portfolio_id"
    t.index ["purchase_key", "asset_id"], name: "index_decisions_on_purchase_key_and_asset_id", unique: true, where: "(purchase_key IS NOT NULL)"
    t.index ["replaces_id"], name: "index_decisions_on_replaces_id"
  end

  create_table "dividend_payments", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "dividend_id", null: false
    t.bigint "portfolio_id", null: false
    t.decimal "shares_held", precision: 24, scale: 12, null: false
    t.decimal "total_amount", precision: 15, scale: 2, null: false
    t.datetime "updated_at", null: false
    t.index ["portfolio_id", "dividend_id"], name: "index_dividend_payments_on_portfolio_id_and_dividend_id", unique: true
  end

  create_table "dividends", force: :cascade do |t|
    t.decimal "amount_per_share", precision: 10, scale: 4, null: false
    t.bigint "asset_id", null: false
    t.datetime "created_at", null: false
    t.string "currency", default: "USD", null: false
    t.date "ex_date", null: false
    t.date "pay_date"
    t.datetime "updated_at", null: false
    t.index ["asset_id", "ex_date"], name: "index_dividends_on_asset_id_and_ex_date", unique: true
    t.index ["asset_id"], name: "index_dividends_on_asset_id"
    t.index ["ex_date"], name: "index_dividends_on_ex_date"
  end

  create_table "earnings_events", force: :cascade do |t|
    t.decimal "actual_eps", precision: 10, scale: 4
    t.bigint "asset_id", null: false
    t.boolean "confirmed", default: true, null: false
    t.datetime "created_at", null: false
    t.decimal "estimated_eps", precision: 10, scale: 4
    t.date "report_date", null: false
    t.integer "timing", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id", "report_date"], name: "index_earnings_events_on_asset_id_and_report_date", unique: true
    t.index ["asset_id"], name: "index_earnings_events_on_asset_id"
    t.index ["report_date"], name: "index_earnings_events_on_report_date"
  end

  create_table "error_events", force: :cascade do |t|
    t.string "app_line"
    t.jsonb "backtrace", default: [], null: false
    t.datetime "created_at", null: false
    t.string "exception_class", null: false
    t.string "fingerprint", null: false
    t.datetime "first_seen_at", null: false
    t.string "job_class"
    t.datetime "last_seen_at", null: false
    t.text "message"
    t.integer "occurrences", default: 1, null: false
    t.string "reference"
    t.string "request_method"
    t.jsonb "request_params", default: {}, null: false
    t.string "request_path"
    t.string "source", default: "other", null: false
    t.datetime "updated_at", null: false
    t.index ["fingerprint"], name: "index_error_events_on_fingerprint", unique: true
    t.index ["last_seen_at"], name: "index_error_events_on_last_seen_at"
    t.index ["reference"], name: "index_error_events_on_reference"
  end

  create_table "exit_prices", force: :cascade do |t|
    t.bigint "portfolio_id", null: false
    t.bigint "asset_id", null: false
    t.string "side", null: false
    t.decimal "price", precision: 15, scale: 4, null: false
    t.datetime "set_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "crossed_at"
    t.decimal "crossed_price", precision: 15, scale: 4
    t.date "snoozed_until"
    t.index ["asset_id"], name: "index_exit_prices_on_asset_id"
    t.index ["portfolio_id", "asset_id", "side"], name: "index_exit_prices_on_portfolio_id_and_asset_id_and_side", unique: true
    t.index ["portfolio_id"], name: "index_exit_prices_on_portfolio_id"
    t.check_constraint "price > 0::numeric", name: "exit_prices_price_positive"
  end

  create_table "fear_greed_readings", force: :cascade do |t|
    t.string "classification", null: false
    t.jsonb "component_data", default: {}
    t.datetime "created_at", null: false
    t.datetime "fetched_at", null: false
    t.string "index_type", null: false
    t.string "source", null: false
    t.datetime "updated_at", null: false
    t.integer "value", null: false
    t.index ["index_type", "fetched_at"], name: "index_fear_greed_readings_on_index_type_and_fetched_at"
  end

  create_table "financial_statements", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.datetime "created_at", null: false
    t.string "currency", default: "USD"
    t.jsonb "data", default: {}, null: false
    t.datetime "fetched_at"
    t.date "fiscal_date_ending", null: false
    t.integer "fiscal_quarter"
    t.integer "fiscal_year"
    t.string "period_type", null: false
    t.string "source"
    t.string "statement_type", null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id", "statement_type", "period_type", "fiscal_date_ending"], name: "idx_fin_stmts_unique", unique: true
    t.index ["asset_id"], name: "index_financial_statements_on_asset_id"
  end

  create_table "fx_rate_histories", force: :cascade do |t|
    t.string "base_currency", null: false
    t.datetime "created_at", null: false
    t.string "quote_currency", null: false
    t.decimal "rate", precision: 15, scale: 6, null: false
    t.date "rate_date", null: false
    t.string "source", default: "unknown", null: false
    t.datetime "updated_at", null: false
    t.index ["base_currency", "quote_currency", "rate_date"], name: "index_fx_rate_histories_on_pair_and_date", unique: true
    t.index ["rate_date"], name: "index_fx_rate_histories_on_rate_date"
  end

  create_table "fx_rates", force: :cascade do |t|
    t.string "base_currency", null: false
    t.datetime "created_at", null: false
    t.datetime "fetched_at", null: false
    t.string "quote_currency", null: false
    t.decimal "rate", precision: 15, scale: 6, null: false
    t.datetime "updated_at", null: false
    t.index ["base_currency", "quote_currency"], name: "index_fx_rates_on_base_currency_and_quote_currency", unique: true
    t.index ["fetched_at"], name: "index_fx_rates_on_fetched_at"
  end

  create_table "inflation_readings", force: :cascade do |t|
    t.date "month", null: false
    t.decimal "annual_rate", precision: 8, scale: 4, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["month"], name: "index_inflation_readings_on_month", unique: true
  end

  create_table "integrations", force: :cascade do |t|
    t.string "api_key_encrypted"
    t.datetime "calls_reset_at"
    t.integer "connection_status", default: 0, null: false
    t.datetime "created_at", null: false
    t.integer "daily_api_calls", default: 0, null: false
    t.integer "daily_call_limit", default: 500
    t.datetime "last_failure_at"
    t.string "last_failure_tag"
    t.datetime "last_sync_at"
    t.integer "max_requests_per_minute"
    t.integer "minute_calls", default: 0, null: false
    t.datetime "minute_reset_at"
    t.string "provider_name", null: false
    t.string "provider_type", null: false
    t.boolean "requires_api_key", default: true, null: false
    t.jsonb "settings", default: {}, null: false
    t.datetime "updated_at", null: false
    t.index ["connection_status"], name: "index_integrations_on_connection_status"
    t.index ["provider_name"], name: "index_integrations_on_provider_name", unique: true
  end

  create_table "market_holidays", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.integer "market", default: 0, null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["date"], name: "index_market_holidays_on_date"
    t.index ["market", "date"], name: "index_market_holidays_on_market_and_date", unique: true
  end

  create_table "market_index_histories", force: :cascade do |t|
    t.datetime "as_of"
    t.decimal "close_value", precision: 15, scale: 4, null: false
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.datetime "fetched_at"
    t.string "interval", default: "1d", null: false
    t.bigint "market_index_id", null: false
    t.string "source", null: false
    t.string "status", default: "confirmed", null: false
    t.datetime "updated_at", null: false
    t.index ["market_index_id", "date", "interval"], name: "idx_on_market_index_id_date_interval_87f16141b0", unique: true
    t.index ["market_index_id"], name: "index_market_index_histories_on_market_index_id"
  end

  create_table "market_indices", force: :cascade do |t|
    t.decimal "change_percent", precision: 8, scale: 4
    t.datetime "created_at", null: false
    t.string "exchange"
    t.boolean "is_open", default: false, null: false
    t.string "name", null: false
    t.string "symbol", null: false
    t.datetime "updated_at", null: false
    t.decimal "value", precision: 15, scale: 4
    t.index ["symbol"], name: "index_market_indices_on_symbol", unique: true
  end

  create_table "news_articles", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "image_url"
    t.datetime "published_at", null: false
    t.string "related_ticker"
    t.string "source", null: false
    t.text "summary"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "url"
    t.index ["published_at"], name: "index_news_articles_on_published_at"
    t.index ["related_ticker", "published_at"], name: "index_news_articles_on_ticker_and_published"
    t.index ["related_ticker"], name: "index_news_articles_on_related_ticker"
    t.index ["url"], name: "index_news_articles_on_url", unique: true
  end

  create_table "notifications", force: :cascade do |t|
    t.text "body"
    t.datetime "created_at", null: false
    t.bigint "notifiable_id"
    t.string "notifiable_type"
    t.integer "notification_type", default: 0, null: false
    t.boolean "read", default: false, null: false
    t.datetime "read_at"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.string "path"
    t.index ["notifiable_type", "notifiable_id"], name: "index_notifications_on_notifiable"
    t.index ["user_id", "created_at"], name: "index_notifications_on_user_id_and_created_at"
    t.index ["user_id", "read"], name: "index_notifications_on_user_id_and_read"
  end

  create_table "otp_recovery_codes", force: :cascade do |t|
    t.string "code_digest", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id", "consumed_at"], name: "index_otp_recovery_codes_on_user_id_and_consumed_at"
    t.index ["user_id"], name: "index_otp_recovery_codes_on_user_id"
  end

  create_table "plans", force: :cascade do |t|
    t.bigint "portfolio_id", null: false
    t.integer "stocks_share", null: false
    t.integer "crypto_share", null: false
    t.integer "fixed_income_share", null: false
    t.decimal "monthly_contribution", precision: 15, scale: 2, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["portfolio_id"], name: "index_plans_on_portfolio_id", unique: true
  end

  create_table "portfolio_snapshots", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "currency", null: false
    t.date "date", null: false
    t.bigint "portfolio_id", null: false
    t.decimal "total_value", precision: 15, scale: 2, null: false
    t.datetime "updated_at", null: false
    t.boolean "outdated", default: false, null: false
    t.index ["date"], name: "index_portfolio_snapshots_on_date"
    t.index ["portfolio_id", "date"], name: "index_portfolio_snapshots_on_portfolio_id_and_date", unique: true
  end

  create_table "portfolios", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "inception_date"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.jsonb "before_buying", default: {}, null: false
    t.index ["user_id"], name: "index_portfolios_on_user_id", unique: true
  end

  create_table "positions", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.decimal "avg_cost", precision: 15, scale: 4, null: false
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.string "labels", default: [], array: true
    t.date "maturity_date"
    t.text "notes"
    t.datetime "opened_at"
    t.bigint "portfolio_id", null: false
    t.decimal "shares", precision: 24, scale: 12, null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.jsonb "ended_exits", default: [], null: false
    t.index ["asset_id"], name: "index_positions_on_asset_id"
    t.index ["maturity_date"], name: "index_positions_on_maturity_date", where: "(maturity_date IS NOT NULL)"
    t.index ["portfolio_id", "asset_id", "status"], name: "index_positions_on_portfolio_id_and_asset_id_and_status"
    t.index ["portfolio_id"], name: "index_positions_on_portfolio_id"
    t.index ["status"], name: "index_positions_on_status"
  end

  create_table "push_subscriptions", force: :cascade do |t|
    t.string "auth_key", null: false
    t.datetime "created_at", null: false
    t.string "endpoint", null: false
    t.datetime "last_delivered_at"
    t.string "p256dh_key", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint", unique: true
    t.index ["user_id"], name: "index_push_subscriptions_on_user_id"
  end

  create_table "report_checks", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.boolean "listed", default: true, null: false
    t.datetime "checked_at"
    t.string "read_accession"
    t.integer "attempts", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id"], name: "index_report_checks_on_asset_id", unique: true
  end

  create_table "saved_links", force: :cascade do |t|
    t.bigint "portfolio_id", null: false
    t.bigint "asset_id", null: false
    t.string "url", null: false
    t.string "title"
    t.text "quote"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id"], name: "index_saved_links_on_asset_id"
    t.index ["portfolio_id"], name: "index_saved_links_on_portfolio_id"
  end

  create_table "savings_lots", force: :cascade do |t|
    t.bigint "savings_statement_id", null: false
    t.string "issuer", null: false
    t.string "series", null: false
    t.date "matures_on"
    t.decimal "titles", precision: 18, scale: 4, null: false
    t.decimal "price", precision: 18, scale: 8, null: false
    t.decimal "value", precision: 15, scale: 2, null: false
    t.decimal "rate", precision: 8, scale: 4, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["savings_statement_id"], name: "index_savings_lots_on_savings_statement_id"
  end

  create_table "savings_statements", force: :cascade do |t|
    t.bigint "portfolio_id", null: false
    t.string "provider", null: false
    t.date "period_start", null: false
    t.date "period_end", null: false
    t.decimal "opening_total", precision: 15, scale: 2, null: false
    t.decimal "closing_total", precision: 15, scale: 2, null: false
    t.decimal "cash", precision: 15, scale: 2, null: false
    t.decimal "deposited", precision: 15, scale: 2, null: false
    t.decimal "withdrawn", precision: 15, scale: 2, null: false
    t.jsonb "purchases", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["portfolio_id", "provider", "period_end"], name: "index_savings_statements_on_month", unique: true
    t.index ["portfolio_id"], name: "index_savings_statements_on_portfolio_id"
  end

  create_table "scheduled_charges", force: :cascade do |t|
    t.bigint "scheduled_purchase_id", null: false
    t.date "due_on", null: false
    t.boolean "happened", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["scheduled_purchase_id", "due_on"], name: "index_scheduled_charges_on_scheduled_purchase_id_and_due_on", unique: true
  end

  create_table "scheduled_purchases", force: :cascade do |t|
    t.bigint "portfolio_id", null: false
    t.string "issuer", null: false
    t.decimal "amount", precision: 15, scale: 2, null: false
    t.integer "weekday"
    t.integer "month_day"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["portfolio_id"], name: "index_scheduled_purchases_on_portfolio_id"
    t.check_constraint "(weekday IS NULL) <> (month_day IS NULL)", name: "scheduled_purchases_one_rhythm"
  end

  create_table "site_config_changes", force: :cascade do |t|
    t.bigint "admin_id", null: false
    t.datetime "created_at", null: false
    t.string "key", null: false
    t.string "new_value"
    t.string "old_value"
    t.datetime "updated_at", null: false
    t.index ["admin_id"], name: "index_site_config_changes_on_admin_id"
    t.index ["created_at"], name: "index_site_config_changes_on_created_at"
    t.index ["key"], name: "index_site_config_changes_on_key"
  end

  create_table "site_configs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.string "value", default: "", null: false
    t.index ["key"], name: "index_site_configs_on_key", unique: true
  end

  create_table "split_adjustments", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.datetime "created_at", null: false
    t.date "ex_date", null: false
    t.integer "ratio_from", null: false
    t.integer "ratio_to", null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id", "ex_date"], name: "index_split_adjustments_on_asset_id_and_ex_date", unique: true
    t.index ["asset_id"], name: "index_split_adjustments_on_asset_id"
  end

  create_table "stock_splits", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.datetime "created_at", null: false
    t.date "ex_date", null: false
    t.integer "ratio_from", null: false
    t.integer "ratio_to", null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id", "ex_date"], name: "index_stock_splits_on_asset_id_and_ex_date", unique: true
    t.index ["asset_id"], name: "index_stock_splits_on_asset_id"
  end

  create_table "system_logs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.decimal "duration_seconds", precision: 10, scale: 3
    t.text "error_message"
    t.string "log_uid"
    t.string "module_name", null: false
    t.integer "severity", default: 0, null: false
    t.string "task_name", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_system_logs_on_created_at"
    t.index ["module_name"], name: "index_system_logs_on_module_name"
    t.index ["severity", "created_at"], name: "index_system_logs_on_severity_and_created_at"
    t.index ["severity"], name: "index_system_logs_on_severity"
  end

  create_table "technical_observations", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.datetime "created_at", null: false
    t.jsonb "indicator_snapshot", default: {}, null: false
    t.string "observation_type", null: false
    t.datetime "observed_at", null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id", "observation_type", "observed_at"], name: "index_obs_on_asset_type_date"
    t.index ["asset_id"], name: "index_technical_observations_on_asset_id"
    t.index ["observed_at"], name: "index_technical_observations_on_observed_at"
  end

  create_table "technical_readings", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.datetime "calculated_at", null: false
    t.datetime "created_at", null: false
    t.jsonb "readings", default: {}, null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id"], name: "index_technical_readings_on_asset_id", unique: true
  end

  create_table "trades", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.datetime "created_at", null: false
    t.string "currency", default: "USD", null: false
    t.datetime "discarded_at"
    t.datetime "executed_at", null: false
    t.string "external_id"
    t.decimal "fee", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "fx_rate_at_execution", precision: 15, scale: 8
    t.bigint "portfolio_id", null: false
    t.bigint "position_id"
    t.decimal "price_per_share", precision: 15, scale: 4, null: false
    t.decimal "shares", precision: 24, scale: 12, null: false
    t.integer "side", null: false
    t.decimal "total_amount", precision: 15, scale: 2, null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id"], name: "index_trades_on_asset_id"
    t.index ["discarded_at"], name: "index_trades_on_discarded_at"
    t.index ["executed_at"], name: "index_trades_on_executed_at"
    t.index ["portfolio_id", "asset_id"], name: "index_trades_on_portfolio_id_and_asset_id"
    t.index ["portfolio_id", "executed_at"], name: "index_trades_on_portfolio_and_executed"
    t.index ["portfolio_id", "external_id"], name: "index_trades_on_portfolio_and_external_id", unique: true, where: "(external_id IS NOT NULL)"
    t.index ["portfolio_id"], name: "index_trades_on_portfolio_id"
    t.index ["position_id"], name: "index_trades_on_position_id"
    t.index ["side"], name: "index_trades_on_side"
  end

  create_table "trend_scores", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.datetime "calculated_at", null: false
    t.datetime "created_at", null: false
    t.integer "direction", default: 0, null: false
    t.jsonb "factors", default: {}
    t.integer "label", default: 0, null: false
    t.integer "score", null: false
    t.datetime "updated_at", null: false
    t.index ["asset_id", "calculated_at"], name: "index_trend_scores_on_asset_id_and_calculated_at"
    t.index ["asset_id"], name: "index_trend_scores_on_asset_id"
    t.index ["score"], name: "index_trend_scores_on_score"
  end

  create_table "usage_events", force: :cascade do |t|
    t.string "name", null: false
    t.string "screen"
    t.jsonb "properties", default: {}, null: false
    t.datetime "occurred_at", null: false
    t.index ["name", "occurred_at"], name: "index_usage_events_on_name_and_occurred_at"
    t.index ["occurred_at"], name: "index_usage_events_on_occurred_at"
  end

  create_table "users", force: :cascade do |t|
    t.string "avatar_url"
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.string "full_name", null: false
    t.datetime "onboarded_at"
    t.datetime "otp_enrolled_at"
    t.datetime "otp_last_used_at"
    t.text "otp_secret"
    t.string "password_digest", null: false
    t.string "preferred_currency", default: "USD", null: false
    t.integer "role", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["role"], name: "index_users_on_role"
  end

  create_table "watchlist_items", force: :cascade do |t|
    t.bigint "asset_id", null: false
    t.datetime "created_at", null: false
    t.decimal "entry_price", precision: 15, scale: 4
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id", "asset_id"], name: "index_watchlist_items_on_user_id_and_asset_id", unique: true
  end

  add_foreign_key "alert_events", "alert_rules"
  add_foreign_key "alert_events", "users"
  add_foreign_key "alert_preferences", "users"
  add_foreign_key "alert_rules", "users"
  add_foreign_key "asset_fundamentals", "assets"
  add_foreign_key "asset_price_histories", "assets"
  add_foreign_key "asset_risks", "company_reports"
  add_foreign_key "assistant_messages", "assistant_conversations", on_delete: :cascade
  add_foreign_key "audit_logs", "users"
  add_foreign_key "company_reports", "assets"
  add_foreign_key "decisions", "assets"
  add_foreign_key "decisions", "decisions", column: "replaces_id", on_delete: :nullify
  add_foreign_key "decisions", "portfolios"
  add_foreign_key "dividend_payments", "dividends"
  add_foreign_key "dividend_payments", "portfolios"
  add_foreign_key "dividends", "assets"
  add_foreign_key "earnings_events", "assets"
  add_foreign_key "exit_prices", "assets"
  add_foreign_key "exit_prices", "portfolios"
  add_foreign_key "financial_statements", "assets"
  add_foreign_key "market_index_histories", "market_indices"
  add_foreign_key "notifications", "users"
  add_foreign_key "otp_recovery_codes", "users"
  add_foreign_key "plans", "portfolios"
  add_foreign_key "portfolio_snapshots", "portfolios"
  add_foreign_key "portfolios", "users"
  add_foreign_key "positions", "assets"
  add_foreign_key "positions", "portfolios"
  add_foreign_key "push_subscriptions", "users"
  add_foreign_key "report_checks", "assets"
  add_foreign_key "saved_links", "assets"
  add_foreign_key "saved_links", "portfolios"
  add_foreign_key "savings_lots", "savings_statements"
  add_foreign_key "savings_statements", "portfolios"
  add_foreign_key "scheduled_charges", "scheduled_purchases"
  add_foreign_key "scheduled_purchases", "portfolios"
  add_foreign_key "site_config_changes", "users", column: "admin_id"
  add_foreign_key "split_adjustments", "assets"
  add_foreign_key "stock_splits", "assets"
  add_foreign_key "technical_observations", "assets"
  add_foreign_key "technical_readings", "assets"
  add_foreign_key "trades", "assets"
  add_foreign_key "trades", "portfolios"
  add_foreign_key "trades", "positions"
  add_foreign_key "trend_scores", "assets"
  add_foreign_key "watchlist_items", "assets"
  add_foreign_key "watchlist_items", "users"
end
