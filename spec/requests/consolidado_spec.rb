require "rails_helper"

RSpec.describe "Consolidado", type: :request do
  let(:user) { create(:user, preferred_currency: "MXN", onboarded_at: Time.current) }
  let(:portfolio) do
    (user.portfolio || create(:portfolio, user: user)).tap { |p| p.update!(inception_date: 2.years.ago.to_date) }
  end
  let(:asset) { create(:asset, :stock, symbol: "WALMEX", currency: "MXN", current_price: 12) }

  before { login_as(user) }

  def snapshot(days_ago, value)
    portfolio.snapshots.create!(date: days_ago.days.ago.to_date, currency: "MXN",
                                total_value: value)
  end

  def with_history
    create(:position, portfolio: portfolio, asset: asset, shares: 100, avg_cost: 10, status: :open)
    snapshot(60, 1_000)
    snapshot(1, 1_200)
  end

  describe "GET /portfolio" do
    it "renders the four blocks" do
      with_history
      CetesRateHistory.record(term: "28", date: 2.years.ago.to_date, rate: 10.0)

      get portfolio_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("PATRIMONIO TOTAL · MXN")
      expect(response.body).to include(I18n.t("portfolios.show.como_ha_ido"))
      expect(response.body).to include(I18n.t("portfolios.show.valio_la_pena"))
      expect(response.body).to include(I18n.t("portfolios.show.como_repartido"))
    end

    it "reads a portfolio that matches buy-and-hold as level, not ahead" do
      with_history
      create(:trade, portfolio: portfolio, asset: asset, side: :buy, shares: 100,
                     price_per_share: 10, currency: "MXN", executed_at: 400.days.ago)
      create(:asset_price_history, asset: asset, date: 400.days.ago.to_date, close: 10)
      snapshot(400, 1_000)
      create(:asset_price_history, asset: asset, date: 1.day.ago.to_date, close: 12)
      get portfolio_path

      expect(response.body).to include(I18n.t("portfolios.show.igual_hold"))
      expect(response.body).to include("no cambiaron el resultado")
      expect(response.body).not_to include(I18n.t("portfolios.show.vas_arriba"))
    end

    # D2 finally earns its debut: this is the chart PriceChartController was
    # written for, with two series rather than a 60px sparkline.
    it "mounts the chart with both series" do
      with_history

      get portfolio_path

      expect(response.body).to include('data-controller="chart"')
      expect(response.body).to include("--color-positive-fg")
      expect(response.body).to include("--color-fg-subtle")
    end

    # The hole used bg-white, and bg-bg-canvas in dark, inside a card on bg-bg-surface.
    it "cuts the donut's hole out of the card's own surface" do
      with_history

      get portfolio_path

      hole = Capybara.string(response.body).find("[style*='conic-gradient']").find(:xpath, "following-sibling::div")
      expect(hole[:class].split).to include("bg-bg-surface")
      expect(hole[:class]).not_to match(/bg-white|bg-bg-canvas/)
    end

    # A day-old portfolio has no return to compare, so nothing claims a flat one.
    it "states no return and no comparison before the curve exists" do
      create(:position, portfolio: portfolio, asset: asset, shares: 100, avg_cost: 10, status: :open)
      snapshot(0, 1_200)

      get portfolio_path

      expect(response.body).not_to include("en el periodo")
      expect(response.body.scan(I18n.t("portfolios.show.sin_comparacion")).size).to eq(3)
      expect(response.body).not_to include(I18n.t("portfolios.show.twr_nota"))
    end

    it "does not offer a cash breakdown the instance cannot back" do
      with_history

      get portfolio_path

      expect(response.body).not_to include("Disponible")
      expect(response.body).not_to include("Saldo disponible")
    end

    it "says there is no curve rather than drawing an empty one" do
      get portfolio_path

      expect(response.body).to include(I18n.t("portfolios.show.sin_historial_titulo"))
      expect(response.body).not_to include('data-controller="chart"')
    end
  end

  describe "the day chip on the patrimonio total" do
    def render_with_yesterday(total)
      create(:position, portfolio: portfolio, asset: asset, shares: 100, avg_cost: 10, status: :open)
      snapshot(1, total)

      get portfolio_path
    end

    it "draws a day that did not move as neutral, not as a gain" do
      render_with_yesterday(1_200)

      expect(response.body).to match(%r{bg-bg-muted text-fg-subtle">\s*0\.0% · vs. registro de ayer})
      expect(response.body).not_to include("+0.0%")
    end

    it "draws a day that fell as negative" do
      render_with_yesterday(2_400)

      expect(response.body).to match(%r{bg-negative-bg text-negative-fg">\s*−50\.0% · vs. registro de ayer})
    end

    it "draws a day that rose as positive" do
      render_with_yesterday(1_000)

      expect(response.body).to match(%r{bg-positive-bg text-positive-fg">\s*\+20\.0% · vs. registro de ayer})
    end
  end

  describe "the comparison cards" do
    it "says it cannot compare when no CETES rate precedes the period" do
      with_history

      get portfolio_path

      expect(response.body).to include(I18n.t("portfolios.show.sin_comparacion"))
    end

    it "compares with the IPC over the same dates, and says it is a price index" do
      with_history
      ipc = create(:market_index, symbol: "IPC")
      create(:market_index_history, market_index: ipc, date: 60.days.ago.to_date, close_value: 50_000)
      create(:market_index_history, market_index: ipc, date: 1.day.ago.to_date, close_value: 51_000)

      get portfolio_path

      expect(response.body).to include(I18n.t("portfolios.show.vs_ipc"))
      expect(response.body).to include("sin dividendos")
    end

    it "says it cannot compare with the IPC when its history does not reach the period" do
      with_history

      get portfolio_path

      expect(response.body).not_to include("sin dividendos")
    end

    describe "the same money in SPY" do
      let(:tsla) { create(:asset, :stock, symbol: "TSLA", currency: "USD", current_price: 15) }
      let(:spy) { create(:asset, :etf, symbol: "SPY", currency: "USD") }

      before do
        user.update!(preferred_currency: "USD")
        create(:position, portfolio: portfolio, asset: tsla, shares: 100, avg_cost: 10, status: :open)
        create(:trade, portfolio: portfolio, asset: tsla, side: :buy, shares: 100, price_per_share: 10,
                       currency: "USD", executed_at: 60.days.ago)
        create(:asset_price_history, asset: spy, date: Date.current, close: 200)
      end

      it "states both amounts and the gap for an account in dollars" do
        create(:asset_price_history, asset: spy, date: 60.days.ago.to_date, close: 100)

        get portfolio_path

        expect(response.body).to include("−USD 500")
        expect(response.body).to include("Lo tuyo vale USD 1,500", "en SPY valdría USD 2,000")
        expect(response.body).to include("Sin contar dividendos ni comisiones")
      end

      it "names the purchase it has no SPY price for, and prints no figure" do
        get portfolio_path

        expect(response.body).to include("No hay precio de SPY para el #{I18n.l(60.days.ago.to_date, format: :long)}")
        expect(response.body).not_to include("en SPY valdría")
      end

      it "leaves out the cards that only an account in pesos can fill" do
        get portfolio_path

        expect(response.body).not_to include("VS CETES")
        expect(response.body).not_to include(I18n.t("portfolios.show.vs_ipc"))
        expect(response.body).not_to include("cambia la moneda")
      end
    end

    it "states the time-weighted caveat whenever a card has a figure" do
      with_history
      CetesRateHistory.record(term: "28", date: 2.years.ago.to_date, rate: 10.0)

      get portfolio_path

      expect(response.body).to include(I18n.t("portfolios.show.twr_nota"))
    end
  end

  # Bullet caught one stock_splits query per asset once a portfolio held two.
  describe "valuing a portfolio of several assets" do
    it "loads every asset's splits with its trades" do
      other = create(:asset, :stock, symbol: "AMXL", currency: "MXN", current_price: 15)
      [ asset, other ].each do |held|
        position = create(:position, portfolio: portfolio, asset: held, shares: 100, avg_cost: 10, status: :open)
        create(:trade, portfolio: portfolio, position: position, asset: held, side: :buy, shares: 100,
                       price_per_share: 10, currency: "MXN", executed_at: 400.days.ago)
        create(:asset_price_history, asset: held, date: 380.days.ago.to_date, open: 10, high: 10, low: 10, close: 10)
      end
      snapshot(60, 1_000)
      snapshot(1, 2_700)
      CetesRateHistory.record(term: "28", date: 2.years.ago.to_date, rate: 10.0)

      get portfolio_path

      expect(response).to have_http_status(:ok)
    end
  end

  describe "the period selector" do
    it "honours the period asked for" do
      with_history

      get portfolio_path(period: "3M")

      expect(response.body).to include(I18n.t("portfolios.show.periodo.m3"))
      expect(response).to have_http_status(:ok)
    end

    it "does not break on a period it does not know" do
      get portfolio_path(period: "../../etc/passwd")

      expect(response).to have_http_status(:ok)
    end
  end

  describe "when the FX rate is missing" do
    it "degrades rather than raising" do
      usd = create(:asset, :stock, symbol: "AAPL", currency: "USD", current_price: 100)
      create(:position, portfolio: portfolio, asset: usd, shares: 5, avg_cost: 80, status: :open)

      get portfolio_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(I18n.t("comun.sin_tc_titulo"))
    end
  end

  describe "the allocation by sector" do
    def hold_sector(symbol, sector)
      held = create(:asset, :stock, symbol: symbol, currency: "MXN", current_price: 10, sector: sector)
      create(:position, portfolio: portfolio, asset: held, shares: 10, avg_cost: 8, status: :open)
    end

    it "reads by asset type unless the sector is asked for" do
      hold_sector("WALMEX", "Consumer Defensive")

      get portfolio_path

      expect(response.body).to include(I18n.t("portfolios.show.por_tipo", currency: "MXN"))
      expect(response.body).not_to include("Consumo defensivo")
    end

    it "reads by sector when asked, in es-MX, with the toggle marking where you are" do
      hold_sector("WALMEX", "Consumer Defensive")
      hold_sector("FEMSA", nil)

      get portfolio_path(por: "sector")

      expect(response.body).to include(I18n.t("portfolios.show.por_sector", currency: "MXN"))
      expect(response.body).to include("Consumo defensivo")
      expect(response.body).to include(I18n.t("portfolios.show.sector.sin_sector"))
      expect(response.body).to match(/aria-current="true"[^>]*>Sector</)
    end

    it "reads a stock's sector from the provider's overview when the column is blank, and an ETF as an ETF" do
      blank = hold_sector("AVGO", nil)
      create(:asset_fundamental, asset: blank.asset, period_label: "OVERVIEW", metrics: { "sector" => "Technology" })
      etf = create(:asset, :etf, symbol: "VOO", currency: "MXN", current_price: 10, sector: nil)
      create(:position, portfolio: portfolio, asset: etf, shares: 10, avg_cost: 8, status: :open)

      get portfolio_path(por: "sector")

      expect(response.body).to include("Tecnología")
      expect(response.body).not_to include(I18n.t("portfolios.show.sector.sin_sector"))
      expect(response.body).to include(I18n.t("comun.tipo_activo.etf"))
    end

    it "falls back to the asset type view for a view it does not know" do
      get portfolio_path(por: "nope")

      expect(response.body).to include(I18n.t("portfolios.show.por_tipo", currency: "MXN"))
    end
  end

  describe "the dollar exposure" do
    def hold_usd(price_updated_at: Time.current)
      usd = create(:asset, :stock, symbol: "AAPL", currency: "USD", current_price: 100, price_updated_at: price_updated_at)
      create(:position, portfolio: portfolio, asset: usd, shares: 10, avg_cost: 80, status: :open)
      create(:fx_rate, base_currency: "USD", quote_currency: "MXN", rate: 20)
    end

    it "states the share held in dollars and what a 5% drop would do, in pesos" do
      hold_usd
      create(:position, portfolio: portfolio, asset: asset, shares: 100, avg_cost: 10, status: :open)

      get portfolio_path

      expect(response.body).to include(I18n.t("portfolios.show.dolar_titulo"))
      expect(response.body).to include("94% de tu patrimonio")
      expect(response.body).to include("MXN 1,000 menos")
    end

    it "drops the block over a quote that is too old" do
      hold_usd(price_updated_at: 6.days.ago)

      get portfolio_path

      expect(response.body).not_to include(I18n.t("portfolios.show.dolar_titulo"))
    end

    it "drops the block when the patrimonio is not read in pesos" do
      user.update!(preferred_currency: "USD")
      hold_usd

      get portfolio_path

      expect(response.body).not_to include(I18n.t("portfolios.show.dolar_titulo"))
    end
  end

  describe "the lists the Consolidado does not carry" do
    it "keeps all four tabs reachable at /positions" do
      with_history

      %w[open closed dividends trades].each do |tab|
        get positions_path(tab: tab)
        expect(response).to have_http_status(:ok), "#{tab} tab is gone"
      end
    end

    # Slice 1's precedent: routable, with no nav entry, as a decision.
    it "has no entry in the shell nav" do
      get portfolio_path

      expect(response.body).not_to include(%(href="#{positions_path}"))
    end
  end
end
