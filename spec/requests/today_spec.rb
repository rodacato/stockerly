require "rails_helper"

RSpec.describe "Hoy", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user, password: "password123", onboarded_at: Time.current, preferred_currency: "MXN") }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }

  before do
    create(:fx_rate, base_currency: "USD", quote_currency: "MXN", rate: 17)
    login_as(user)
  end

  def hold(symbol, cost: 100, rate: 20, **asset)
    held = create(:asset, symbol: symbol, name: "#{symbol} Inc.", **asset)
    position = create(:position, portfolio: portfolio, asset: held, shares: 10, avg_cost: cost)
    create(:trade, portfolio: portfolio, asset: held, position: position, side: :buy, shares: 10,
                   price_per_share: cost, currency: "USD", fx_rate_at_execution: rate, executed_at: 2.months.ago)
    held
  end

  def page
    get dashboard_path
    expect(response).to have_http_status(:ok)
    response.parsed_body.css("main").text.squish
  end

  it "asks for the purchases first when there are none" do
    expect(page).to include("Todavía no conozco tus compras")
    expect(page).not_to include("no tienes que hacer nada")
  end

  it "says there is nothing to do, and whether he wins in each currency" do
    hold("NVDA", cost: 100, rate: 20, current_price: 110)

    expect(page).to include("Hoy no tienes que hacer nada", "Ganas 100 USD contra lo que pagaste. En pesos pierdes 1,300 MXN.", "Sin precio de salida")
  end

  it "puts a crossed exit first, and keeps it after the price recovers" do
    hold("AAPL", current_price: 200)
    nvda = hold("NVDA", current_price: 150)
    create(:exit_price, portfolio: portfolio, asset: nvda, price: 135, crossed_at: 1.day.ago, crossed_price: 134)

    text = page
    expect(text).to include("Tienes 1 cosa por contestar", "NVDA Inc. llegó a tu precio de salida",
                            "Pusiste 135 USD. Llegó a 134 y hoy está en 150.", "Falta tu respuesta")
    expect(text).not_to include("no tienes que hacer nada")
    expect(text.rindex("NVDA Inc.")).to be < text.rindex("AAPL Inc.")
  end

  it "never says all is well over a price too old to check the exit" do
    nvda = hold("NVDA", current_price: 150, price_updated_at: 5.days.ago)
    hold("AAPL", current_price: 200)
    create(:exit_price, portfolio: portfolio, asset: nvda, price: 135)

    expect(page).to include("No sé si hoy tienes algo por contestar", "mi último precio es de hace 5 días. Sales si baja a 135 USD.")
  end

  it "says the first prices are on their way, and stops saying it once a source failed" do
    nvda = hold("NVDA", current_price: nil, price_updated_at: nil)
    expect(page).to include("Todavía no hay precios", "Ya anoté NVDA Inc.", "hasta que arranquen las tareas automáticas")

    register_queue_worker
    text = page
    expect(text).to include("Estoy trayendo tus precios", "ya puedes escribir a cuánto saldrías")
    expect(text).not_to include("viejo")

    nvda.update!(last_sync_error: "timeout")
    expect(page).to include("No sé si hoy tienes algo por contestar", "NVDA Inc.: todavía no tengo su precio.")
  end

  it "promises no price for one that is not followed any more" do
    hold("NVDA", current_price: nil, price_updated_at: nil, sync_status: :disabled)

    expect(page).to include("No sé si hoy tienes algo por contestar")
  end

  it "keeps the calm but names the old price when nothing watches it" do
    hold("NVDA", current_price: 150, price_updated_at: 5.days.ago)
    hold("AAPL", current_price: 200)

    expect(page).to include("Hoy no tienes que hacer nada", "NVDA Inc.: mi último precio es de hace 5 días.")
  end

  it "does not call it a quiet day while a purchase is waiting" do
    nvda = hold("NVDA", current_price: 150)
    create(:decision, portfolio: portfolio, asset: nvda, kind: :buy, amount: 200)

    expect(page).to include("Tienes 1 cosa por contestar", "Quedaste en comprar 200 USD de NVDA Inc.")
    expect(response.parsed_body.at_css("main h1").text).to include("Tienes 1 cosa")
  end

  it "stands without a price or a rate" do
    hold("NVDA", current_price: nil, price_updated_at: nil)

    expect(page).to include("Todavía no hay precios", "Sin dato", "Sin precio")
  end

  it "reads the market from its high of the year" do
    index = create(:market_index, symbol: "SPX")
    create(:market_index_history, market_index: index, date: 40.days.ago.to_date, close_value: 6_000)
    create(:market_index_history, market_index: index, date: Date.current, close_value: 5_100)

    expect(page).to include("El mercado está en caída", "−15%", "Nadie sabe si ya tocó fondo.")
  end

  it "names what is coming for what he holds" do
    nvda = hold("NVDA", current_price: 150)
    create(:earnings_event, asset: nvda, report_date: 2.days.from_now)

    expect(page).to include("Lo que viene", "NVDA presenta sus resultados")
  end

  it "folds a long list and keeps what he only follows apart" do
    10.times { |n| hold("SYM#{n}X", current_price: 150) }
    create(:watchlist_item, user: user, asset: create(:asset, symbol: "GOOG"))

    expect(page).to include("Ver las otras 2", "También sigues:", "GOOG")
  end

  it "says tomorrow by Mexico City's day, not the server's" do
    event = { date: Date.new(2026, 12, 5), days: 1 }
    travel_to(Time.utc(2026, 12, 4, 1)) { expect(ApplicationController.helpers.upcoming_day(event)).to eq("5 dic") }
    travel_to(Time.utc(2026, 12, 4, 7)) { expect(ApplicationController.helpers.upcoming_day(event)).to eq("Mañana") }
  end
end
