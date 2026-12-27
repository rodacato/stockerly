require "rails_helper"

RSpec.describe "Reviewing a decision", type: :request do
  let(:user) { create(:user, onboarded_at: Time.current) }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }
  let(:nvda) { create(:asset, symbol: "NVDA", name: "Nvidia", current_price: 120) }
  let(:day) { LocalDay.today - 4.months }

  before do
    create(:position, portfolio: portfolio, asset: nvda, shares: 2, avg_cost: 100)
    spy = create(:asset, :etf, symbol: "SPY")
    { day => 500, LocalDay.today => 550 }.each { |date, close| AssetPriceHistory.create!(asset: spy, date: date, interval: "1d", close: close, source: "t") }
    login_as(user)
  end

  def decide(kind = :keep, **attrs) = create(:decision, portfolio: portfolio, asset: nvda, kind: kind, reason: "Sus chips", price: 100, created_at: day.noon, **attrs)
  def text = response.parsed_body.css("main").text.squish
  def review(decision) = get(decision_path(decision)).then { text }
  def hoy = get(dashboard_path).then { text }

  it "brings it up in Hoy after three months, without making it urgent, until it is reviewed" do
    decision = decide
    expect(hoy).to include("Hoy no tienes que hacer nada", "Para ver con calma", "Cómo salió lo que decidiste de Nvidia")

    expect(review(decision)).to include("te la quedaste", "“Sus chips”", "Estaba en 100 USD y hoy está en 120. 100 USD puestos ese día hoy serían: Nvidia 120 USD En el S&P 500 110 USD", "Míralos por separado")
    patch decision_path(decision)
    expect(hoy).not_to include("Para ver con calma")
    expect(review(decision)).not_to include("Ya la revisé")
  end

  it "leaves a recent one, and a plan never made, out of Hoy" do
    decide(created_at: 1.month.ago)
    decide(:buy, amount: 200)

    expect(hoy).not_to include("Para ver con calma")
  end

  it "reads a purchase by its own amount, and a sale by what it would be" do
    expect(review(decide(:buy, amount: 200, settled_at: day.noon))).to include("200 USD puestos ese día", "Nvidia 240 USD", "220 USD")
    expect(review(decide(:sell, part: "half", settled_at: day.noon))).to include("Por cada 100 USD que vendiste, hoy tendrías: Si te la quedabas 120 USD Si lo ponías en el S&P 500 110 USD")
  end

  it "reads the price of that day in today's shares after a split" do
    decision = decide(price: 1000)
    SplitAdjustment.create!(asset: nvda, ex_date: 1.month.ago.to_date, ratio_from: 1, ratio_to: 10)

    expect(review(decision)).to include("Nvidia 120 USD")
  end

  it "gives no figure for either side when one is missing" do
    decision = decide
    AssetPriceHistory.where(date: day).delete_all
    expect(review(decision)).to include("Me falta el dato del S&P 500")
    expect(text).not_to include("120 USD")

    nvda.update!(price_updated_at: 6.days.ago)
    expect(review(decision)).to include("Me falta un precio reciente de Nvidia")
  end

  it "does not open someone else's decision" do
    get decision_path(create(:decision, asset: nvda))
    expect(response).to have_http_status(:not_found)
  end
end
