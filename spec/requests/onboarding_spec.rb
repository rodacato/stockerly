require "rails_helper"

RSpec.describe "First boot", type: :request do
  let(:user) { create(:user, :admin, onboarded_at: nil) }
  let!(:portfolio) { create(:portfolio, user: user) }

  before { login_as_without_onboarding(user) }

  def note(**params) = post(onboarding_note_holding_path, params: { asset_symbol: "AAPL", shares: "2", price_per_share: "180.5", executed_at: LocalDay.today.iso8601, **params })

  it "says what the app is for and asks for no key" do
    get onboarding_start_path

    page = response.parsed_body
    expect(page.at_css("h1").text).to eq("Piensa antes de comprar o vender")
    expect(page.text).to include("No necesitas ninguna llave")
    expect(page.css("input[name*=key]")).to be_empty
    expect(page.css("nav")).to be_empty
  end

  it "notes a purchase by hand, adding the asset, which then asks for its price" do
    EventBus.subscribe(Administration::Events::AssetCreated, MarketData::Handlers::SyncAssetOnCreation)
    expect { note }.to have_enqueued_job(ProcessEventJob).with("MarketData::Handlers::SyncAssetOnCreation", anything)

    expect(response).to redirect_to(onboarding_notices_path)
    expect(portfolio.open_positions.sole).to have_attributes(shares: 2, avg_cost: 180.5)
    expect(portfolio.trades.sole.currency).to eq("USD")
  end

  it "moves the start of his history back to the day he bought" do
    portfolio.update!(inception_date: LocalDay.today)
    note(executed_at: 90.days.ago.to_date.iso8601)

    expect(portfolio.reload.inception_date).to eq(90.days.ago.to_date)
  end

  it "refuses a mistyped year" do
    note(executed_at: "0024-03-01")

    expect(response.parsed_body.at_css("[role=alert]").text).to include("no es válida")
    expect(portfolio.trades).to be_empty
  end

  it "takes a Mexican one in pesos" do
    note(asset_symbol: "IVVPESO.MX")

    expect(portfolio.trades.sole.currency).to eq("MXN")
  end

  it "keeps what he typed and says what is wrong" do
    note(shares: "0")

    expect(response).to have_http_status(:unprocessable_content)
    page = response.parsed_body
    expect(page.at_css("[role=alert]").text).to eq("Cuántas debe ser mayor que 0")
    expect(page.at_css("[name=price_per_share]")["value"]).to eq("180.5")
    expect(page.at_css("option[selected]")["value"]).to eq("AAPL")
    expect(portfolio.trades).to be_empty
  end

  it "adds nothing for a symbol outside the list" do
    expect { note(asset_symbol: "NADA") }.not_to change(Asset, :count)

    expect(response).to have_http_status(:unprocessable_content)
  end

  it "says what he already noted when he comes back" do
    note
    get onboarding_start_path

    expect(response.parsed_body.at_css("[role=status]").text).to include("Apple Inc.")
  end

  it "opens the statement screen without leaving first boot" do
    get new_trade_import_path

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.css("nav")).to be_empty
    expect(response.parsed_body.css("a").pluck("href")).to include(onboarding_start_path)

    create(:asset, symbol: "AAPL")
    file = "asset_symbol,side,shares,price_per_share,currency,executed_at,external_id\nAAPL,buy,1,100,USD,2026-01-05,order-1\n"
    post trade_imports_path, params: { contenido: file }
    expect(response).to redirect_to(onboarding_notices_path)
    expect(portfolio.trades.count).to eq(1)

    post preview_trade_import_path, params: { contenido: file }
    expect(response.parsed_body.css("main a").pluck("href")).to include(onboarding_notices_path)
    expect(response.parsed_body.css("main a").pluck("href")).not_to include(holdings_path)
  end

  it "really saves a notice switch before first boot ends" do
    create(:alert_preference, user: user, urgent_email: false) unless user.alert_preference

    patch update_preferences_path, params: { urgent_email: true }

    expect(response).to have_http_status(:ok)
    expect(user.reload.alert_preference.urgent_email).to be(true)
  end

  it "warns that notices will not go out while nothing attends the queue" do
    get onboarding_notices_path
    expect(response.body).to include("bin/jobs")

    register_queue_worker
    get onboarding_notices_path
    expect(response.body).not_to include("bin/jobs")
  end

  it "ends in Hoy and fetches what the comparisons read" do
    expect { post onboarding_finish_path }.to have_enqueued_job(RefreshFxRatesJob).and have_enqueued_job(SyncMarketIndicesJob)

    expect(response).to redirect_to(dashboard_path)
    expect(user.reload).to be_onboarded
    expect(Asset.where(symbol: "SPY")).to exist
  end

  it "keeps the rest of the app closed until it ends" do
    get holdings_path
    expect(response).to redirect_to(onboarding_start_path)
  end

  it "cannot be opened again once it ended" do
    user.update!(onboarded_at: Time.current)

    [ onboarding_start_path, onboarding_notices_path, onboarding_security_path ].each do |path|
      get path
      expect(response).to redirect_to(dashboard_path)
    end
    expect { note }.not_to change(Trade, :count)
  end
end
