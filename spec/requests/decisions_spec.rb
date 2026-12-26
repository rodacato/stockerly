require "rails_helper"

RSpec.describe "Mis decisiones", type: :request do
  let(:user) { create(:user, onboarded_at: Time.current) }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }
  let(:asset) { create(:asset, symbol: "NVDA", name: "Nvidia", current_price: 150) }

  before do
    create(:position, portfolio: portfolio, asset: asset, shares: 2, avg_cost: 180)
    login_as(user)
  end

  def section(id) = response.parsed_body.at_css("section[aria-labelledby=#{id}]")&.text.to_s.squish
  def open_list = get(decisions_path).then { section("abiertas") }
  def journal = section("historial")
  def write(**params) = post(market_asset_decisions_path("NVDA"), params: { kind: "keep", reason: "Sigue creciendo" }.merge(params))

  def buy = create(:decision, portfolio: portfolio, asset: asset, kind: :buy, amount: 200, price: 150)

  it "says there is nothing open, and where decisions are written" do
    expect(open_list).to include("No tienes ninguna.", "Ir a Hoy")
    expect(open_list).not_to include("Vigilando")
  end

  it "takes a removed exit out of the open list and leaves it in the journal" do
    write(exit_price: "135")
    expect(open_list).to include("Nvidia", "Sales si baja a 135 USD", "Vigilando")

    delete market_asset_exit_path("NVDA", portfolio.exit_prices.sole), headers: { "Referer" => decisions_url }
    expect(response).to redirect_to(decisions_url)

    expect(open_list).to include("No tienes ninguna.")
    expect(journal).to include("quitaste tu salida si baja a 135 USD", "te la quedaste, y sales si baja a 135 USD", "“Sigue creciendo”", "Estaba en 150 USD")
  end

  it "says it cannot watch an exit written in words" do
    write(exit_note: "Si cambian a quien la dirige")

    expect(open_list).to include("Si cambian a quien la dirige", "Esto no lo puedo vigilar: te toca a ti.")
    expect(open_list).not_to include("Vigilando")
  end

  it "keeps those words until another keep rewrites them" do
    write(exit_note: "Si cambian a quien la dirige")
    buy
    expect(open_list).to include("Si cambian a quien la dirige")

    get market_asset_path("NVDA", decidir: "keep")
    expect(response.parsed_body.at_css("#exit_note")["value"]).to eq("Si cambian a quien la dirige")

    write(exit_note: "")
    expect(open_list).not_to include("Si cambian a quien la dirige")
  end

  it "is on pause, not watching, over an old price" do
    write(exit_price: "135")
    asset.update!(price_updated_at: 6.days.ago)

    expect(open_list).to include("En pausa: mi último precio es viejo")
    expect(open_list).not_to include("Vigilando")
  end

  it "stops watching what is no longer held" do
    write(exit_price: "135")
    portfolio.positions.sole.update!(status: :closed)

    expect(open_list).to include("No tienes ninguna.")
  end

  it "asks for the answer an exit is waiting for" do
    create(:exit_price, portfolio: portfolio, asset: asset, crossed_at: 1.hour.ago, crossed_price: 119)

    expect(open_list).to include("Ya llegó. Falta tu respuesta", "Contestar sobre NVDA")
  end

  it "confirms a purchase and undoes it from the journal" do
    buy
    expect(open_list).to include("Quedaste en comprar 200 USD", "Ya la compré")

    purchase = portfolio.decisions.buy.sole
    post market_asset_decision_path("NVDA", purchase)
    expect(open_list).to include("No tienes ninguna.")
    expect(journal).to include("Hecho el", "Deshacer")

    delete market_asset_decision_path("NVDA", purchase)
    expect(open_list).to include("Quedaste en comprar 200 USD")
  end

  it "keeps every purchase he has not made, whatever he answers afterwards" do
    2.times { buy }
    write

    expect(open_list.scan("Quedaste en comprar 200 USD de Nvidia").size).to eq(2)

    patch market_asset_decision_path("NVDA", portfolio.decisions.buy.first)
    expect(open_list.scan("Quedaste en comprar 200 USD de Nvidia").size).to eq(1)
  end

  it "says where a reached price will be heard" do
    write(exit_price: "135")
    expect(open_list).to include("Esta instalación todavía no manda avisos al teléfono")

    user.alert_preference&.destroy
    create(:alert_preference, user: user, push: true)
    create(:push_subscription, user: user)
    allow(Notifications::Domain::WebPushDelivery).to receive(:configured?).and_return(true)
    expect(open_list).to include("Te aviso al teléfono")

    user.push_subscriptions.destroy_all
    user.alert_preference.update!(urgent_email: true)
    expect(open_list).to include("Te aviso por correo")

    SiteConfig.set("email_notifications_enabled", "false")
    expect(open_list).not_to include("Te aviso por correo")

    allow(Notifications::Domain::WebPushDelivery).to receive(:configured?).and_return(false)
    expect(open_list).to include("Esta instalación no manda avisos.")
  end

  it "dates a Mexican evening on its own day" do
    create(:decision, portfolio: portfolio, asset: asset, kind: :keep, reason: "De noche", created_at: Time.utc(2026, 12, 27, 2))
    get decisions_path

    expect(journal).to include("26 de diciembre de 2026")
  end

  it "counts only the last word on an asset as open" do
    write(kind: "sell", part: "all")
    write

    expect(open_list).not_to include("Quedaste en vender")
    expect(journal).to include("quisiste vender toda")
  end
end
