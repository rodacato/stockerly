require "rails_helper"

RSpec.describe "Answering a crossed exit price", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user, onboarded_at: Time.current, preferred_currency: "MXN") }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }
  let(:asset) { create(:asset, symbol: "NVDA", name: "Nvidia", current_price: 130) }
  let!(:below) { create(:exit_price, portfolio: portfolio, asset: asset, price: 135, crossed_at: 1.hour.ago, crossed_price: 134) }
  let!(:above) { create(:exit_price, portfolio: portfolio, asset: asset, side: "above", price: 250) }

  before do
    create(:fx_rate, base_currency: "USD", quote_currency: "MXN", rate: 17)
    position = create(:position, portfolio: portfolio, asset: asset, shares: 2, avg_cost: 180)
    create(:trade, portfolio: portfolio, asset: asset, position: position, side: :buy, shares: 2, price_per_share: 180,
                   currency: "USD", fx_rate_at_execution: 20, executed_at: 2.months.ago)
    login_as(user)
  end

  def text = response.parsed_body.css("main").text.squish
  def hoy = get(dashboard_path).then { text }
  def nvda(**query) = get(market_asset_path("NVDA", **query)).then { text }
  def answer(**params) = post(market_asset_decisions_path("NVDA"), params: { reason: "Porque sí" }.merge(params))
  def shown = response.parsed_body.css("main form input[type=hidden]").reject { |field| field["name"].in?(%w[authenticity_token _method]) }.group_by { |field| field["name"] }
                     .to_h { |name, fields| name.end_with?("[]") ? [ name.delete_suffix("[]"), fields.pluck("value") ] : [ name, fields.first["value"] ] }
  def options = response.parsed_body.css("nav[aria-labelledby=decidir] a").map { |link| link.text.strip }
  def sides = portfolio.exit_prices.order(:side).pluck(:side)

  it "asks in Hoy and offers three answers, none chosen, with what he loses today" do
    expect(hoy).to include("Tienes 1 cosa por contestar", "Contestar sobre NVDA")

    expect(nvda).to include("Nvidia llegó a tu precio de salida", "Pierdes 100 USD contra lo que pagaste. En pesos pierdes 2,780 MXN.", "el dólar cuesta menos que cuando compraste")
    expect(options).to eq(%w[Vender Esperar Quedármela])
    expect(response.parsed_body.css("nav [aria-current=true]")).to be_empty
  end

  it "waits once: quiet until the day, then asks again without that option" do
    answer(kind: "wait", days: "7")
    expect(hoy).to include("Hoy no tienes que hacer nada", "Esperas hasta el")
    expect(nvda).to include("Ya llegó. Esperas hasta el")

    travel_to(7.days.from_now) do
      asset.update!(price_updated_at: Time.current)
      login_as(user)
      expect(hoy).to include("Tienes 1 cosa por contestar")
      nvda
      expect(options).to eq(%w[Vender Quedármela])

      answer(kind: "wait", days: "7")
      expect(flash[:alert]).to include("Ya habías esperado con NVDA")
      expect(portfolio.decisions.wait.count).to eq(1)
    end
  end

  it "leaves an agreed sale in Hoy until he made it, and gives the exits back when undone" do
    answer(kind: "sell", part: "half")
    sale = portfolio.decisions.sell.sole
    expect(hoy).to include("Tienes 1 cosa por contestar", "Quedaste en vender Nvidia: la mitad", "Quedaste en venderla")
    expect(hoy).not_to include("Contestar sobre NVDA")

    post market_asset_decision_path("NVDA", sale)
    expect(sides).to eq(%w[above])
    expect(hoy).to include("Hoy no tienes que hacer nada", "Sales si sube a 250 USD")
    expect(hoy).not_to include("ya la vendiste")
    expect(nvda).to include("Dijiste que ya vendiste: la mitad", "te quedan 1 NVDA", "Lo que te queda no lo vigilo", "Subir mis compras")

    delete market_asset_decision_path("NVDA", sale)
    expect(portfolio.exit_prices.below.sole).to have_attributes(price: 135, crossed_price: 134)
    expect(hoy).to include("Quedaste en vender Nvidia: la mitad")
  end

  it "stops asking for the sale once it is uploaded" do
    answer(kind: "sell", part: "half")
    post market_asset_decision_path("NVDA", portfolio.decisions.sell.sole)
    create(:trade, portfolio: portfolio, asset: asset, position: portfolio.positions.sole, side: :sell, shares: 1, price_per_share: 130, currency: "USD", executed_at: 3.days.ago)

    expect(nvda).not_to include("Dijiste que ya vendiste")
  end

  it "keeps asking for the sale when only an old one is uploaded" do
    answer(kind: "sell", part: "half")
    post market_asset_decision_path("NVDA", portfolio.decisions.sell.sole)
    create(:trade, portfolio: portfolio, asset: asset, position: portfolio.positions.sole, side: :sell, shares: 1, price_per_share: 130, currency: "USD", executed_at: 1.year.ago)

    expect(nvda).to include("Dijiste que ya vendiste")
  end

  it "says what waiting and selling would mean, and keeps the reason he has it" do
    AssetPriceHistory.insert_all!(Array.new(60) { |n| { asset_id: asset.id, date: (60 - n).days.ago.to_date, interval: "1d", close: n == 20 ? 200 : 100, source: "t", fetched_at: Time.current } })
    create(:decision, portfolio: portfolio, asset: asset, kind: :keep, reason: "Sus chips", created_at: 1.month.ago)

    expect(nvda(decidir: "wait")).to include("cayó 50%. Otra igual serían unos 130 USD menos")
    expect(nvda(decidir: "sell")).to include("1 NVDA, unos 130 USD. En esa parte pierdes 50 USD.")

    answer(kind: "wait", days: "7")
    expect(nvda).to include("“Sus chips”", "“Porque sí”")
  end

  it "ends both exits when all of it is sold, and never doubles one written since" do
    answer(kind: "sell", part: "all")
    sale = portfolio.decisions.sell.sole
    2.times { post market_asset_decision_path("NVDA", sale) }
    expect(sides).to be_empty

    create(:exit_price, portfolio: portfolio, asset: asset, price: 100)
    delete market_asset_decision_path("NVDA", sale)
    expect(portfolio.exit_prices.pluck(:side, :price)).to contain_exactly([ "below", 100 ], [ "above", 250 ])
  end

  it "keeps it, with another price or with none" do
    expect(nvda(decidir: "keep")).to include("Si no pones otro, te quedas sin aviso de ese lado.")
    answer(kind: "keep", exit_price: "110")
    expect(portfolio.exit_prices.below.sole).to have_attributes(price: 110, crossed_at: nil)
    expect(hoy).to include("Hoy no tienes que hacer nada", "Sales si")

    portfolio.exit_prices.below.sole.cross!(105.to_d)
    nvda(decidir: "keep")
    answer(**shown)
    expect(sides).to eq(%w[above])
  end

  describe "when the price moves with the form open" do
    before { below.move_to!(120) }

    def falls_to(price)
      asset.update!(current_price: price, price_updated_at: Time.current)
      Trading::UseCases::WatchExitPrices.call(asset_id: asset.id, price: price)
    end

    it "keeps asking about an exit crossed since, which the form never said was crossed" do
      nvda(decidir: "keep")
      falls_to(115)
      answer(**shown)

      expect(portfolio.exit_prices.below.sole).to have_attributes(price: 120, crossed_price: 115)
      expect(hoy).to include("Tienes 1 cosa por contestar")
    end

    it "keeps the side he meant, and counts an exit already passed as reached" do
      nvda(decidir: "keep")
      asset.update!(current_price: 115)
      answer(**shown, exit_price: "125")

      expect(portfolio.exit_prices.below.sole).to have_attributes(price: 125, crossed_price: 115)
      expect(portfolio.exit_prices.above.sole.price).to eq(250)
      expect(portfolio.user.notifications.count).to eq(1)
      expect(hoy).to include("Tienes 1 cosa por contestar")
    end

    it "remembers that side when the form comes back for another mistake" do
      nvda(decidir: "keep")
      asset.update!(current_price: 115)
      2.times { answer(**shown, reason: "", exit_price: "125") }
      answer(**shown, exit_price: "125")

      expect(portfolio.exit_prices.below.sole).to have_attributes(price: 125, crossed_price: 115)
    end

    it "reads an exit typed again against the price of the form that came back" do
      above.destroy!
      nvda(decidir: "keep")
      asset.update!(current_price: 115)
      answer(**shown, reason: "", exit_price: "118")
      answer(**shown, exit_price: "125")

      expect(portfolio.exit_prices.above.sole).to have_attributes(price: 125, crossed_at: nil)
    end

    it "takes no price from a link" do
      nvda(decidir: "keep", exit_price: "95", seen_price: "1", kept_exit: "95", kept_price: "1")

      expect(shown).to include("seen_price" => "130.0")
      expect(shown.keys).not_to include("kept_exit", "kept_price")
    end
  end

  it "drops the agreed sale when he changes his mind" do
    answer(kind: "sell", part: "all")
    expect(nvda).to include("¿Cambiaste de idea?")

    answer(kind: "keep", exit_price: "110")
    expect(hoy).to include("Hoy no tienes que hacer nada")
  end

  it "takes no answer over a stale price, and says where to look" do
    asset.update!(price_updated_at: 6.days.ago)

    expect(nvda).to include("Mi último precio es de hace 6 días: revisa el de hoy en tu broker.", "Mi precio es viejo")
    expect(options).to be_empty
    answer(kind: "wait", days: "7")
    expect(flash[:alert]).to include("El precio de NVDA es viejo")
    expect(portfolio.decisions).to be_empty
  end

  it "does not settle someone else's sale" do
    foreign = create(:decision, asset: asset, kind: :sell, part: "all")

    post market_asset_decision_path("NVDA", foreign)
    expect(response).to have_http_status(:not_found)
  end
end
