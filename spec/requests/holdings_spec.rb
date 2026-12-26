require "rails_helper"

RSpec.describe "Compras", type: :request do
  let(:user) { create(:user, onboarded_at: Time.current, preferred_currency: "MXN") }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }

  before do
    create(:fx_rate, base_currency: "USD", quote_currency: "MXN", rate: 17)
    login_as(user)
  end

  def hold(symbol, cost:, price:, shares: 10, **asset)
    held = create(:asset, symbol: symbol, name: symbol, current_price: price, **asset)
    position = create(:position, portfolio: portfolio, asset: held, shares: shares, avg_cost: cost)
    create(:trade, portfolio: portfolio, asset: held, position: position, side: :buy, shares: shares, price_per_share: cost,
                   currency: "USD", fx_rate_at_execution: 20, executed_at: 2.months.ago)
    held
  end

  def page(**query)
    get holdings_path(**query)
    expect(response).to have_http_status(:ok)
    response.parsed_body.css("main").text.squish
  end

  it "asks for the purchases when there are none" do
    expect(page).to include("Todavía no conozco tus compras", "Subir mis compras")
  end

  it "says how it goes in both currencies, agreeing with the sum of the holdings" do
    hold("NVDA", cost: 100, price: 80, sector: "Technology")
    hold("KO", cost: 50, price: 60, sector: "Consumer Defensive")

    text = page
    expect(text).to include("Vas perdiendo", "−100 USD", "Lo que tienes te costó 1,500 USD. Hoy vale 1,400: 7% menos.", "En pesos pierdes 6,200 MXN.", "20.00 pesos en promedio y hoy cuesta 17.00")
    expect(portfolio.open_positions.sum(&:total_gain)).to eq(-100)
  end

  it "names the sector it leans on, and never reads a fund as something else" do
    hold("NVDA", cost: 100, price: 100, sector: "Technology")
    hold("QQQ", cost: 100, price: 60, asset_type: :etf)

    expect(page).to include("63% de lo que tienes es Tecnología", "Fondos, sin saber qué traen dentro 38%", "No sé cuáles trae cada uno")
  end

  it "keeps the purchases one by one behind a tap, the latest first" do
    asset = hold("NVDA", cost: 100, price: 80)
    21.times { |n| create(:trade, portfolio: portfolio, asset: asset, position: portfolio.positions.sole, side: :buy, shares: 1, price_per_share: 160, currency: "USD", fx_rate_at_execution: 20, executed_at: (n + 1).days.ago) }

    expect(page).to include("Tus 22 compras, una por una", "−50%", "Ver todas")
    expect(response.parsed_body.at_css("details")["open"]).to be_nil
    expect(response.parsed_body.css("details li").size).to eq(20)

    expect(page(todas: 1)).not_to include("Ver todas")
    expect(response.parsed_body.css("details li").size).to eq(22)
  end

  it "keeps the history when everything was sold, without saying it knows nothing" do
    asset = hold("NVDA", cost: 100, price: 80)
    position = portfolio.positions.sole
    create(:trade, portfolio: portfolio, asset: asset, position: position, side: :sell, shares: 10, price_per_share: 90, currency: "USD", fx_rate_at_execution: 20, executed_at: 1.month.ago)
    position.update!(status: :closed, shares: 0, closed_at: 1.month.ago)

    expect(page).to include("Hoy no tienes ninguna inversión", "Tus inversiones, con lo que ya vendiste", "Tu compra")
    get dashboard_path
    expect(response.body).to include("Hoy no tienes ninguna inversión")
    expect(response.body).not_to include("Todavía no conozco")
  end

  it "comes back here from a purchase" do
    hold("NVDA", cost: 100, price: 80)
    back = Nokogiri::HTML(page && response.body).at_css("details li a")["href"]
    get back

    back = response.parsed_body.at_css("main header a")
    expect(back.text).to include("Volver a Compras")
    get back["href"]
    expect(response.parsed_body.at_css("details")["open"]).not_to be_nil
  end

  it "sets the result beside the same money elsewhere, and says what is missing" do
    hold("NVDA", cost: 100, price: 80)
    CetesRateHistory.record(term: "28", date: 3.months.ago.to_date, rate: 9)

    expect(page).to include("El mismo dinero en otro lado", "Tus inversiones Pierdes 6,400 MXN", "En el S&P 500 Me falta el dato", "En CETES Ganas", "No cuenta dividendos")
  end

  it "leaves the figure out without a price or a rate, and names the old ones" do
    asset = hold("NVDA", cost: 100, price: 80, price_updated_at: 6.days.ago)
    expect(page).to include("Algunos precios son viejos: NVDA.")

    asset.update!(current_price: nil)
    expect(page).to include("Me falta el precio de NVDA.")

    asset.update!(current_price: 80)
    FxRate.delete_all
    expect(page).not_to include("Vas perdiendo")
  end
end
