require "rails_helper"

RSpec.describe "Deciding on an asset", type: :request do
  let(:user) { create(:user, onboarded_at: Time.current, preferred_currency: "MXN") }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }
  let(:asset) { create(:asset, symbol: "NVDA", name: "Nvidia", current_price: 150) }

  before do
    create(:fx_rate, base_currency: "USD", quote_currency: "MXN", rate: 17)
    login_as(user)
  end

  def hold(held = asset)
    position = create(:position, portfolio: portfolio, asset: held, shares: 2, avg_cost: 180)
    create(:trade, portfolio: portfolio, asset: held, position: position, side: :buy, shares: 2, price_per_share: 180,
                   currency: "USD", fx_rate_at_execution: 20, executed_at: 2.months.ago)
  end

  def page(**query)
    get market_asset_path(asset.symbol, **query)
    text
  end

  def text = response.parsed_body.css("main").text.squish

  def decide(**params) = post(market_asset_decisions_path(asset.symbol), params: params)

  it "tells the facts in words, and says which ones it does not have" do
    hold
    create(:asset_fundamental, asset: asset, period_label: "OVERVIEW", metrics: { "revenue_growth" => "0.22" })

    expect(page).to include("Pierdes 60 USD y en pesos pierdes 2,100 MXN.", "Pagaste 180 USD en promedio", "Vende 22% más que hace un año",
                            "Qué tan cara está No tengo este dato", "Todavía no escribes por qué la tienes.", "¿Qué piensas hacer?")
    expect(response.parsed_body.css("form[action$='/decisions']")).to be_empty
  end

  it "says how many years of earnings the price pays, or that there are none" do
    fundamental = create(:asset_fundamental, asset: asset, period_label: "OVERVIEW", metrics: { "eps" => "5" })
    expect(page).to include("Pagas 30 años de sus ganancias")

    fundamental.update!(metrics: { "eps" => "-2" })
    expect(page).to include("Todavía no gana dinero")
  end

  it "keeps the reason and the exit price, and shows both on return" do
    hold
    decide(kind: "keep", reason: "Sigue creciendo", exit_price: "135")
    follow_redirect!

    expect(text).to include("“Sigue creciendo”", "Sales si baja a 135 USD: perderías 90 USD contra lo que pagaste.")
  end

  it "folds the facts while deciding, with nothing chosen" do
    hold

    expect(page(decidir: "sell")).not_to include("Cómo está")
    expect(response.parsed_body.css("input[type=radio]").size).to eq(3)
    expect(response.parsed_body.css("input[type=radio][checked]")).to be_empty
  end

  it "writes down a sale and a purchase it will not make" do
    hold
    decide(kind: "sell", reason: "Pesa mucho", part: "half")
    follow_redirect!
    expect(response.body).to include("quieres vender la mitad. Yo no vendo")
    expect(text).to include("Quieres vender la mitad, escrito el")

    decide(kind: "buy", reason: "Bajó sin noticias", amount: "1,250")
    follow_redirect!
    expect(text).to include("Quieres comprar 1,250 USD más")
    expect(portfolio.reload.trades.count).to eq(1)
  end

  it "names what is missing and keeps what was typed" do
    hold
    decide(kind: "keep", reason: " ", exit_price: "noventa")
    expect(response).to have_http_status(:unprocessable_content)
    expect(text).to include("Escribe por qué, aunque sea «no sé»", "El precio no es un precio")
    expect(response.parsed_body.at_css("#exit_price")["value"]).to eq("noventa")

    decide(kind: "sell", reason: "Pesa mucho")
    expect(text).to include("Elige cuánto venderías")
    decide(kind: "buy", reason: "Bajó", amount: "0")
    expect(text).to include("La cantidad no es un precio")
    expect(portfolio.decisions).to be_empty
  end

  it "saves nothing over a stale price, whatever the form" do
    hold
    asset.update!(price_updated_at: 5.days.ago)
    expect(page(decidir: "keep")).to include("Con este precio no conviene decidir", "Es de hace 5 días.")
    expect(response.parsed_body.css("form[action$='/decisions']")).to be_empty

    [ { kind: "keep" }, { kind: "sell", part: "all" }, { kind: "buy", amount: "100" } ].each do |params|
      decide(reason: "Porque sí", **params)
      expect(flash[:alert]).to include("El precio de NVDA es viejo")
    end
    expect(portfolio.decisions).to be_empty
  end

  it "takes an exit price off, and only its owner's" do
    hold
    mine = create(:exit_price, portfolio: portfolio, asset: asset)
    foreign = create(:exit_price, asset: asset)

    delete market_asset_exit_path("NVDA", mine)
    expect(portfolio.exit_prices).to be_empty

    delete market_asset_exit_path("NVDA", foreign)
    expect(response).to have_http_status(:not_found)
    expect(foreign.reload).to be_present
  end

  it "explains why a coin has no business to check, and sends a CETE to its numbers" do
    get market_asset_path(create(:asset, :crypto, symbol: "BTC").symbol)
    expect(text).to include("no hay un negocio que revisar", "No la tienes.")

    get market_asset_path(create(:asset, :fixed_income, symbol: "CETE28").symbol)
    expect(response).to redirect_to(market_asset_numbers_path("CETE28"))
  end
end
