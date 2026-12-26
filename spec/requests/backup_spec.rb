require "rails_helper"

RSpec.describe "Mi respaldo", type: :request do
  let(:user) { create(:user, password: "password123", onboarded_at: Time.current) }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }
  let(:nvda) { create(:asset, symbol: "NVDA", current_price: 150) }
  let(:cete) { create(:asset, :fixed_income, symbol: "CETES_28D") }

  before do
    [ 2, 3 ].each { |day| FxRateHistory.create!(base_currency: "USD", quote_currency: "MXN", rate_date: Date.new(2026, 3, day), rate: 18) }
    trade(nvda, :buy, "0.123456789012", 180.5, Time.utc(2026, 3, 2, 16))
    trade(nvda, :sell, "0.023456789012", 190, Time.utc(2026, 3, 3, 16))
    trade(cete, :buy, 100, 9.8, Time.utc(2026, 3, 2, 16), currency: "MXN")
  end

  def trade(asset, side, shares, price, at, currency: "USD")
    position = portfolio.positions.find_by(asset: asset) || create(:position, portfolio: portfolio, asset: asset, shares: shares, avg_cost: price)
    create(:trade, portfolio: portfolio, asset: asset, position: position, side: side, shares: shares, price_per_share: price, currency: currency, executed_at: at)
  end

  def download(file, password: "password123") = post(settings_backup_path, params: { file: file, password: password })

  it "gives back trades the importer reads into an empty portfolio" do
    login_as(user)
    download("trades")
    expect(response.headers["Content-Disposition"]).to include("attachment", ".csv")

    other = create(:user)
    other.portfolio || create(:portfolio, user: other)
    rows = Trading::Domain::CsvRows.call(text: response.body)
    result = Trading::UseCases::ImportTrades.call(user: other.reload, rows: rows, dry_run: false)

    expect(result).to be_success
    expect(other.portfolio.positions.sole).to have_attributes(asset: nvda, shares: 0.1.to_d, avg_cost: 180.5.to_d)
  end

  def restore(csv, into:)
    Trading::UseCases::ImportTrades.call(user: into, rows: Trading::Domain::CsvRows.call(text: csv), dry_run: false)
  end

  it "adds nothing when it is uploaded where it came from" do
    login_as(user)
    download("trades")

    expect { restore(response.body, into: user.reload) }.not_to(change { portfolio.trades.count })
  end

  it "keeps the rate he typed and never applies a split twice, on an empty instance or on this one" do
    portfolio.trades.where(asset: nvda, side: :buy).update_all(shares: 100, price_per_share: 10, fx_rate_at_execution: 19.5)
    portfolio.trades.where(asset: nvda, side: :sell).update_all(shares: 50, price_per_share: 12, executed_at: Time.utc(2026, 6, 2))
    split = { ex_date: Date.new(2026, 6, 1), ratio_from: 1, ratio_to: 10 }
    SplitAdjustment.create!(asset: nvda, **split)
    login_as(user)
    download("trades")
    csv = response.body

    FxRateHistory.create!(base_currency: "USD", quote_currency: "MXN", rate_date: Date.new(2026, 6, 2), rate: 18)
    [ -> { SplitAdjustment.delete_all }, -> { } ].each do |instance|
      instance.call
      other = create(:user)
      other.portfolio || create(:portfolio, user: other)
      expect(restore(csv, into: other.reload)).to be_success
      Trading::Domain::SplitAdjuster.new(asset_id: nvda.id, **split).adjust!

      expect(other.portfolio.positions.sole.shares).to eq(50)
      expect(other.portfolio.trades.buys.sole).to have_attributes(shares: 100, price_per_share: 10, fx_rate_at_execution: 19.5)
    end
  end

  it "refuses to mix its figures with trades still in the old shares, or a split that cannot be" do
    login_as(user)
    row = { asset_symbol: "NVDA", side: "buy", shares: "10", price_per_share: "18", currency: "USD", executed_at: "2026-03-02", fx_rate_at_execution: "18" }
    import = ->(splits) { Trading::UseCases::ImportTrades.call(user: user.reload, rows: [ row.merge(splits_applied: splits) ], dry_run: true) }

    expect(import.("2026-06-01 1:10").failure).to eq([ :unapplied_splits, [ "NVDA" ] ])
    [ "2099-06-01 1:10", "2026-01-01 1:10", "ayer" ].each { |splits| expect(import.(splits).failure.first).to eq(:invalid_rows) }

    portfolio.positions.find_by(asset: nvda).update!(status: :closed)
    plan = create(:decision, portfolio: portfolio, asset: nvda, kind: :buy, amount: 200, exit_side: "below", exit_price: 120, created_at: Time.utc(2026, 5, 1))
    expect(Trading::UseCases::ImportTrades.call(user: user.reload, rows: [ row.merge(splits_applied: "2026-06-01 1:10") ], dry_run: false)).to be_success
    expect(plan.reload.exit_price).to eq(12)
    expect(portfolio.positions.open.find_by(asset: nvda).shares).to eq(10)
  end

  it "says why it refused the file" do
    login_as(user)
    row = { asset_symbol: "NVDA", side: "buy", shares: "10", price_per_share: "18", currency: "USD", executed_at: "2026-03-02" }

    post preview_trade_import_path, params: { contenido: [ row.keys, row.values ].map { |cells| cells.join(",") }.then { |head, body| "#{head},splits_applied\n#{body},2026-06-01 1:10" } }
    expect(response.body).to include("todavía no aplica")
  end

  it "carries what no broker can give back, and the fixed income the importer refuses" do
    create(:exit_price, portfolio: portfolio, asset: nvda, price: 135)
    create(:decision, portfolio: portfolio, asset: nvda, reason: "Sigue creciendo")
    create(:watchlist_item, user: user, asset: create(:asset, symbol: "GOOG"))
    login_as(user)
    download("all")

    data = response.parsed_body
    expect(data["decisions"].sole).to include("symbol" => "NVDA", "reason" => "Sigue creciendo")
    expect(data["exit_prices"].sole).to include("side" => "below", "price" => "135.0")
    expect(data["watchlist"].sole).to include("symbol" => "GOOG")
    expect(data["trades"].pluck("symbol")).to include("CETES_28D")
    expect(response.headers["Cache-Control"]).to include("no-store")
  end

  it "carries no secret of the account or of a provider" do
    create(:integration, provider_name: "Finnhub", api_key_encrypted: "finnhub-secret-key")
    login_as(user)

    %w[all trades].each do |file|
      download(file)
      expect(response.body).not_to include("finnhub-secret-key")
      expect(response.body).not_to include(user.password_digest)
      expect(response.body).not_to include(user.email)
      expect(response.body).not_to match(/password|api_key|otp|token/i)
    end
  end

  it "gives nothing without a session or with a wrong password" do
    download("all")
    expect(response).to redirect_to(login_path)

    login_as(user)
    [ "wrong", "" ].each do |password|
      download("all", password: password)
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.headers["Content-Disposition"]).to be_nil
      expect(response.body).to include("Esa no es tu contraseña.")
    end
  end
end
