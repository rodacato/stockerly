require "rails_helper"

RSpec.describe "Pensar una compra", type: :request do
  let(:user) { create(:user, onboarded_at: Time.current, preferred_currency: "MXN") }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }
  let!(:nvda) { create(:asset, symbol: "NVDA", name: "Nvidia", current_price: 150) }
  let!(:goog) { create(:asset, symbol: "GOOG", name: "Alphabet", current_price: 300) }
  let!(:qqq) { create(:asset, :etf, symbol: "QQQ", name: "Invesco QQQ", current_price: 600) }

  before do
    position = create(:position, portfolio: portfolio, asset: nvda, shares: 2, avg_cost: 180)
    create(:trade, portfolio: portfolio, asset: nvda, position: position, side: :buy, shares: 2, price_per_share: 180, currency: "USD", executed_at: 2.months.ago)
    login_as(user)
  end

  def text = response.parsed_body.css("main").text.squish
  def answered(**answers) = portfolio.update!(before_buying: { "debt" => "no", "savings" => "yes", "horizon" => "long" }.merge(answers.stringify_keys))
  def lines(**given) = { reason: "Bajaron sin noticias", lines: given.transform_values { |amount, exit_price| { amount: amount, exit_price: exit_price } } }

  def save(params) = post(purchases_path, params: params.merge(seen: params[:lines].to_h { |symbol, line| [ symbol.to_s, line[:amount] ] }.sort.to_json))

  it "picks from what he holds, or finds another he tracks and keeps what was marked" do
    get new_purchase_path
    expect(text).to include("Más de lo que ya tengo", "Nvidia")
    expect(response.parsed_body.css("input[checked]")).to be_empty

    get new_purchase_path(symbols: [ "NVDA" ], q: "alph")
    expect(text).to include("Alphabet")
    expect(response.parsed_body.css("input[checked]").pluck("value")).to eq(%w[NVDA])

    get new_purchase_path(q: "")
    expect(text).to include("Elige al menos una.")
  end

  it "asks three questions once, and remembers the answers" do
    get new_purchase_path(symbols: %w[NVDA])
    expect(text).to include("Antes de comprar")

    post answer_purchases_path, params: { symbols: %w[NVDA], debt: "yes", savings: "no" }
    expect(text).to include("Contesta las tres para seguir.")
    expect(text.scan("Falta contestar esta").size).to eq(1)

    post answer_purchases_path, params: { symbols: %w[NVDA], debt: "yes", savings: "no", horizon: "short" }
    follow_redirect!
    expect(text).to include("Dijiste que tienes una deuda cara.", "tres meses de gastos", "en menos de un año", "¿Cuánto, en USD?")
    expect(text).not_to include("Antes de comprar")
  end

  it "shows what the amount changes before saving anything" do
    answered
    create(:fx_rate, base_currency: "USD", quote_currency: "MXN", rate: 20)
    AssetPriceHistory.insert_all!(Array.new(60) { |n| { asset_id: nvda.id, date: (60 - n).days.ago.to_date, interval: "1d", close: n == 20 ? 200 : 100, source: "t", fetched_at: Time.current } })

    post preview_purchases_path, params: lines(NVDA: [ "300", "" ], GOOG: [ "100", "" ])

    expect(text).to include("Son unos 6,000 MXN.", "Tu precio promedio pasaría de 180 a 165 USD.", "Con esta compra, NVDA sería 86% de lo que tienes aquí.",
                            "(−50%), esta compra perdería 150 USD.", "En total, unos 8,000 MXN.")
    expect(portfolio.decisions).to be_empty
  end

  it "calculates again with the token of the form it showed" do
    answered
    ActionController::Base.allow_forgery_protection = true
    get new_purchase_path(symbols: %w[NVDA])
    token = -> { response.parsed_body.at_css("main form input[name=authenticity_token]")["value"] }
    2.times { post preview_purchases_path, params: lines(NVDA: [ "300", "" ]).merge(authenticity_token: token.call) }

    expect(response).to have_http_status(:ok)
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  it "saves once what one form sends twice, and again what it sends changed" do
    answered
    once = lines(NVDA: [ "100", "" ]).merge(form_key: "abc")
    2.times { save once }
    expect(portfolio.decisions.buy.count).to eq(1)

    save lines(NVDA: [ "150", "" ]).merge(form_key: "abc")
    expect(portfolio.decisions.buy.count).to eq(2)

    both = lines(NVDA: [ "100", "" ], GOOG: [ "50", "" ]).merge(form_key: "two")
    save both
    patch market_asset_decision_path("NVDA", portfolio.decisions.buy.where(amount: 100).last)
    2.times { save both }
    expect(portfolio.decisions.open_purchases.pluck(:amount)).to contain_exactly(100, 150, 100, 50)

    patch market_asset_decision_path("GOOG", portfolio.decisions.buy.find_by(asset: goog))
    save both
    expect(portfolio.decisions.open_purchases.pluck(:amount)).to contain_exactly(100, 150, 100, 50)
  end

  it "answers beside the field for a number that cannot be stored" do
    answered
    post preview_purchases_path, params: lines(NVDA: [ "0.001", "0.00001" ])

    expect(response).to have_http_status(:unprocessable_content)
    expect(text).to include("Escribe la cantidad con números", "El precio no se entiende")
  end

  it "never saves an amount whose effect he has not seen" do
    answered
    post purchases_path, params: lines(NVDA: [ "2000", "" ]).merge(seen: { "NVDA" => "200" }.to_json)

    expect(text).to include("Cambiaste una cantidad.")
    expect(portfolio.decisions).to be_empty
  end

  it "leaves pesos and weight out without an exchange rate, never at zero" do
    answered
    post preview_purchases_path, params: lines(NVDA: [ "300", "" ])

    expect(text).to include("Tu precio promedio pasaría")
    expect(text).not_to include("MXN", "0%")
  end

  it "saves one purchase of three, each confirmed on its own" do
    answered
    save lines(NVDA: [ "100", "120" ], GOOG: [ "1,050.50", "" ], QQQ: [ "50", "" ])

    expect(portfolio.decisions.buy.pluck(:amount)).to contain_exactly(100, 1050.5, 50)
    expect(portfolio.decisions.pluck(:purchase_key).uniq.size).to eq(1)
    expect(portfolio.exit_prices).to be_empty

    nvda_purchase = portfolio.decisions.find_by(asset: nvda)
    post market_asset_decision_path("NVDA", nvda_purchase)
    expect(portfolio.exit_prices.sole).to have_attributes(asset: nvda, side: "below", price: 120)
    expect(portfolio.decisions.buy.where(settled_at: nil).count).to eq(2)

    delete market_asset_decision_path("NVDA", nvda_purchase)
    expect(portfolio.exit_prices).to be_empty
  end

  def shown_again(exit_price)
    hidden = %i[seen_price kept_exit kept_price].index_with { |field| response.parsed_body.at_css("input[name='lines[NVDA][#{field}]']")&.[]("value") }
    lines(NVDA: [ "100", exit_price ]).tap { |typed| typed[:lines][:NVDA].merge!(hidden.compact) }
  end

  it "reads an exit typed again against the price of the page that came back" do
    answered
    get new_purchase_path(symbols: %w[NVDA])
    nvda.update!(current_price: 135)
    post preview_purchases_path, params: shown_again("140")
    save shown_again("145")

    expect(portfolio.decisions.buy.sole).to have_attributes(exit_side: "above", exit_price: 145)
  end

  it "keeps the side of an exit the price passed before he saved, and asks about it once he bought" do
    answered
    get new_purchase_path(symbols: %w[NVDA])
    nvda.update!(current_price: 135)
    2.times { post preview_purchases_path, params: shown_again("140") }
    save shown_again("140")

    purchase = portfolio.decisions.buy.sole
    expect(purchase).to have_attributes(exit_side: "below", exit_price: 140, price: 135)

    post market_asset_decision_path("NVDA", purchase)
    expect(portfolio.exit_prices.sole).to have_attributes(side: "below", crossed_price: 135)
    get dashboard_path
    expect(text).to include("Tienes 1 cosa por contestar")

    delete market_asset_decision_path("NVDA", purchase)
    expect(portfolio.exit_prices).to be_empty
  end

  it "keeps the exit an asset already has" do
    answered
    create(:exit_price, portfolio: portfolio, asset: nvda, price: 110)
    get new_purchase_path(symbols: %w[NVDA])
    expect(text).to include("Ya tiene precio de salida: sales si baja a 110 USD. Se queda igual.")

    save lines(NVDA: [ "100", "130" ])
    purchase = portfolio.decisions.buy.sole
    post market_asset_decision_path("NVDA", purchase)
    delete market_asset_decision_path("NVDA", purchase)

    expect(portfolio.exit_prices.sole.price).to eq(110)
  end

  it "drops a purchase of something he does not hold, and says so in the journal" do
    answered
    save lines(GOOG: [ "100", "" ])
    patch market_asset_decision_path("GOOG", portfolio.decisions.sole)

    get decisions_path
    expect(text).to include("No tienes ninguna.", "Alphabet: cambiaste de idea y no la compraste", "quisiste comprar 100 USD")
  end

  it "says an exit on something new starts once the purchase is uploaded" do
    answered
    save lines(GOOG: [ "100", "250" ])
    post market_asset_decision_path("GOOG", portfolio.decisions.sole)

    get decisions_path
    expect(text).to include("Empiezo a vigilarla cuando subas esta compra")
    expect(text).not_to include("Vigilando")
  end

  it "names each mistake beside its asset and keeps what was typed" do
    answered
    post preview_purchases_path, params: lines(NVDA: [ "", "" ], GOOG: [ "cien", "300" ]).merge(reason: "")

    expect(response).to have_http_status(:unprocessable_content)
    expect(text).to include("Escribe por qué", "Escribe cuánto", "Escribe la cantidad con números", "El precio es el precio de hoy")
    expect(response.parsed_body.at_css("#amount_#{goog.id}")["value"]).to eq("cien")
  end

  it "does not think a purchase over a stale price" do
    answered
    goog.update!(price_updated_at: 6.days.ago)

    get new_purchase_path(symbols: %w[GOOG NVDA])
    expect(response.body).to include("El precio de GOOG es viejo")
    expect(text).not_to include("¿Cuánto, en USD?")

    save lines(GOOG: [ "100", "" ])
    expect(portfolio.decisions).to be_empty
  end
end
