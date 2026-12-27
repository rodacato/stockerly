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
    expect(text).to include("Vas perdiendo", "−100 USD", "Lo que tienes te costó 1,500 USD. Hoy vale 1,400 (23,800 MXN): 7% menos.", "En pesos pierdes 6,200 MXN.", "20.00 pesos en promedio y hoy cuesta 17.00")
    expect(portfolio.open_positions.sum(&:total_gain)).to eq(-100)
  end

  it "names the sector it leans on, and never reads a fund as something else" do
    hold("NVDA", cost: 100, price: 100, sector: "Technology")
    hold("QQQ", cost: 100, price: 60, asset_type: :etf)

    expect(page).to include("63% de lo que tienes es Tecnología", "Fondos, sin saber qué traen dentro 38%", "No sé cuáles trae cada uno")
  end

  it "keeps the trades one by one behind a tap, the latest first" do
    asset = hold("NVDA", cost: 100, price: 80)
    21.times { |n| create(:trade, portfolio: portfolio, asset: asset, position: portfolio.positions.sole, side: :buy, shares: 1, price_per_share: 160, currency: "USD", fx_rate_at_execution: 20, executed_at: (n + 1).days.ago) }

    expect(page).to include("Tus 22 movimientos, uno por uno", "−50%", "Ver todos")
    expect(response.parsed_body.at_css("#compras details")["open"]).to be_nil
    expect(response.parsed_body.css("#trades > li").size).to eq(20)

    expect(page(todas: 1)).not_to include("Ver todos")
    expect(response.parsed_body.css("#trades > li").size).to eq(22)
  end

  it "keeps the history when everything was sold, without saying it knows nothing" do
    asset = hold("NVDA", cost: 100, price: 80)
    position = portfolio.positions.sole
    create(:trade, portfolio: portfolio, asset: asset, position: position, side: :sell, shares: 10, price_per_share: 90, currency: "USD", fx_rate_at_execution: 20, executed_at: 1.month.ago)
    position.update!(status: :closed, shares: 0, closed_at: 1.month.ago)

    expect(page).to include("Hoy no tienes ninguna inversión", "Tus inversiones, con lo que ya vendiste", "Tus 2 movimientos", "La que ya vendiste completa", "Perdiste 2,000 MXN")
    get dashboard_path
    expect(response.body).to include("Hoy no tienes ninguna inversión")
    expect(response.body).not_to include("Todavía no conozco")
  end

  it "comes back here from a purchase" do
    hold("NVDA", cost: 100, price: 80)
    back = Nokogiri::HTML(page && response.body).at_css("#trades li a")["href"]
    get back

    back = response.parsed_body.at_css("main header a")
    expect(back.text).to include("Volver a Compras")
    get back["href"]
    expect(response.parsed_body.at_css("#compras details")["open"]).not_to be_nil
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

  it "lists what he holds, the largest first, with its part of the whole" do
    hold("KO", cost: 50, price: 60)
    hold("NVDA", cost: 100, price: 80)
    page

    rows = response.parsed_body.css("[aria-labelledby=lo_que_tienes] li").map { |row| row.text.squish }
    expect(rows).to eq([ "NVDA 800 USD, 57% de lo que tienes Pierdes 200 USD", "KO 600 USD, 43% de lo que tienes Ganas 100 USD" ])
  end

  it "says how the ones behind the tap are doing" do
    { "A" => 200, "B" => 190, "C" => 180, "D" => 170, "E" => 160, "F" => 150, "G" => 20 }.each { |symbol, price| hold(symbol, cost: 100, price: price) }

    expect(page).to include("Ver las otras 2: ganas en 1, pierdes en 1")
  end

  it "keeps the list without the parts when one has no price" do
    hold("NVDA", cost: 100, price: 80)
    hold("KO", cost: 50, price: nil)

    expect(page).to include("NVDA 800 USD Pierdes 200 USD", "KO Sin precio")
  end

  it "says how much rides on the dollar, and nothing when it cannot tell" do
    hold("NVDA", cost: 100, price: 100)
    expect(page).to include("El 100% está en dólares. Si el dólar bajara 5%, valdría 850 MXN menos en pesos.")

    FxRate.delete_all
    expect(page).not_to include("Si el dólar bajara")
  end

  it "sets what it was worth beside what had been put in" do
    hold("NVDA", cost: 100, price: 80)
    expect(page).not_to include("Cómo ha cambiado")

    { 3 => 20_000, 1 => 21_000 }.each { |days, worth| create(:portfolio_snapshot, portfolio: portfolio, date: days.days.ago.to_date, currency: "MXN", total_value: worth) }
    expect(page).to include("Cómo ha cambiado", "lo tuyo valía 20,000 MXN. Desde entonces no metiste ni sacaste nada.", "en ese tiempo ganaste 1,000.")
  end

  it "corrects and deletes a recent trade in its place, and only a recent one" do
    asset = hold("NVDA", cost: 100, price: 80)
    portfolio.trades.sole.update!(created_at: 2.months.ago)
    page
    expect(response.parsed_body.at_css("#trades").text).not_to include("Corregir")

    recent = create(:trade, portfolio: portfolio, asset: asset, position: portfolio.positions.sole, side: :sell, shares: 1, price_per_share: 90, currency: "USD", fx_rate_at_execution: 20, executed_at: 2.days.ago)
    page
    row = response.parsed_body.at_css("#trade_#{recent.id}")
    expect(row.text.squish).to include("Venta,", "1 a 90 USD", "Corregir", "Borrar")
    expect(row.text).not_to include("%")
    expect(row.css("a").pluck("href")).to include(edit_trade_path(recent), confirm_destroy_trade_path(recent))
  end

  it "keeps the dividends and what he follows, and shows neither when there is none" do
    asset = hold("NVDA", cost: 100, price: 80)
    expect(page).not_to include("Un dividendo", "Las que sigues")

    create(:dividend_payment, portfolio: portfolio, dividend: create(:dividend, asset: asset, pay_date: Date.new(2026, 12, 1)), shares_held: 10, total_amount: 4.5)
    WatchlistItem.create!(user: user, asset: create(:asset, symbol: "GOOG", name: "Alphabet", current_price: 300), entry_price: 250)
    WatchlistItem.create!(user: user, asset: asset)

    text = page
    expect(text).to include("Un dividendo que te tocó", "1 dic 2026, por 10 NVDA", "4.5 USD", "Las que sigues y no tienes", "Alphabet +20% desde que la sigues 300 USD")
    expect(response.parsed_body.css("[aria-labelledby=lo_que_sigues] li").size).to eq(1)
  end

  it "shows what he follows before his first purchase" do
    create(:watchlist_item, user: user, asset: create(:asset, symbol: "GOOGL", name: "Alphabet", currency: "USD", current_price: 300), entry_price: 250)

    expect(page).to include(I18n.t("holdings.index.vacio"), "Alphabet +20% desde que la sigues 300 USD")
  end

  it "no longer sends him to the screens it took over" do
    hold("NVDA", cost: 100, price: 80)
    page

    expect(response.parsed_body.css("main a").pluck("href")).not_to include("/assets", "/portfolio", "/positions")
  end

  it "dates a sale by the day it happened, and does not call sold what was typed by mistake" do
    hold("NVDA", cost: 100, price: 80)
    sold = hold("KO", cost: 50, price: 60)
    position = portfolio.positions.find_by(asset: sold)
    create(:trade, portfolio: portfolio, asset: sold, position: position, side: :sell, shares: 10, price_per_share: 60, currency: "USD", fx_rate_at_execution: 20, executed_at: Time.zone.local(2026, 11, 10, 12))
    mistake = hold("PEP", cost: 50, price: 60)
    portfolio.trades.find_by(asset: mistake).discard!
    portfolio.positions.where(asset: [ sold, mistake ]).update_all(status: Position.statuses[:closed], shares: 0, closed_at: Time.current)

    expect(page).to include("La que ya vendiste completa KO Vendida el 10 nov 2026")
  end

  it "says what the only part is when it is not a sector" do
    hold("BTC", cost: 100, price: 80, asset_type: :crypto)

    expect(page).to include("En qué está lo que tienes Cripto 100%")
  end

  it "calls a CETES by its name in Spanish" do
    hold("CETES_28D", cost: 10, price: 10, name: "Mexican Treasury 28 days", asset_type: :fixed_income)

    text = page
    expect(text).to include("CETES")
    expect(text).not_to include("Mexican Treasury")
  end
end
