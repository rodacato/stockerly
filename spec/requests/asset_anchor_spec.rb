require "rails_helper"

# The Análisis anchor and the 52-week range: what the current price is read
# against. CKP-8 / CKP-9, decided as D67. The artboard puts both on Análisis.
RSpec.describe "The asset detail's price anchor", type: :request do
  let(:user) { create(:user, preferred_currency: "MXN", onboarded_at: Time.current) }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }
  let(:asset) { create(:asset, :stock, symbol: "NVDA", currency: "USD", current_price: 120, sync_status: :active) }

  before do
    login_as(user)
    create(:fx_rate, base_currency: "USD", quote_currency: "MXN", rate: 20.0)
  end

  def hold(avg_cost: 100)
    create(:position, portfolio: portfolio, asset: asset, shares: 10, avg_cost: avg_cost, status: :open)
  end

  def with_range(low:, high:)
    create(:asset_fundamental, asset: asset, period_label: "OVERVIEW",
                               metrics: { "fifty_two_week_low" => low.to_s, "fifty_two_week_high" => high.to_s })
  end

  describe "lo tuyo" do
    it "reads the price against your average cost when you hold it" do
      hold(avg_cost: 100)

      get market_asset_numbers_path(asset.symbol)

      expect(response.body).to include(I18n.t("market.mine.titulo"))
      expect(response.body).to include("+20.0%")
    end

    it "renders nothing at all when there is no position" do
      get market_asset_numbers_path(asset.symbol)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(I18n.t("market.mine.titulo"))
    end
  end

  describe "the 52-week range" do
    it "places the price between the year's bounds" do
      with_range(low: 80, high: 200)

      get market_asset_numbers_path(asset.symbol)

      expect(response.body).to include(I18n.t("market.range_52w.titulo"))
      expect(response.body).to include(I18n.t("market.range_52w.low", percent: "50.0%"))
    end

    it "says the price is above its high rather than claiming it is near it" do
      with_range(low: 80, high: 100)

      get market_asset_numbers_path(asset.symbol)

      expect(response.body).to include(I18n.t("market.range_52w.above_high", percent: "20.0%"))
    end

    it "renders nothing when the provider never filled the bounds" do
      get market_asset_numbers_path(asset.symbol)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(I18n.t("market.range_52w.titulo"))
    end

    # D96: your cost on the same track answers "¿compré caro?" against the only
    # reference the screen already had for it.
    it "marks your average cost on the same track when you hold it" do
      hold(avg_cost: 100)
      with_range(low: 80, high: 200)

      get market_asset_numbers_path(asset.symbol)

      expect(response.body).to include(
        I18n.t("market.range_52w.tu_costo", value: ApplicationController.helpers.format_currency_mx(100, currency: "USD"))
      )
    end

    it "marks nothing but the price when the asset is only watched" do
      with_range(low: 80, high: 200)

      get market_asset_numbers_path(asset.symbol)

      expect(response.body).to include(I18n.t("market.range_52w.titulo"))
      expect(response.body).not_to include(I18n.t("market.range_52w.tu_costo", value: ""))
    end
  end

  # D100: the same number, drawn twice — a tick on the year's track and a line
  # over the plot. Neither is an indicator, so neither hides behind a checkbox.
  describe "your cost over the plot" do
    # A range rather than a flat line, because whether the cost falls inside it
    # is the whole question D107 asks.
    def with_closes(from: 90, to: 130)
      [ from, to ].each_with_index do |close, index|
        create(:asset_price_history, asset: asset, date: (index + 1).days.ago.to_date, close: close)
      end
    end

    def chart_anchors(body)
      JSON.parse(Nokogiri::HTML(body).at_css("[data-chart-anchors-value]")["data-chart-anchors-value"])
    end

    it "draws your average cost over the price when you hold it" do
      hold(avg_cost: 100)
      with_closes

      get market_asset_numbers_path(asset.symbol)

      expect(chart_anchors(response.body).pluck("price")).to eq([ 100.0 ])
    end

    it "names the line, since the library draws a title only beside its axis label" do
      hold(avg_cost: 100)
      with_closes

      get market_asset_numbers_path(asset.symbol)

      expect(chart_anchors(response.body).pluck("label")).to eq([ I18n.t("market.precio.anclas.costo") ])
    end

    it "draws nothing over the price for an asset you only watch" do
      with_closes

      get market_asset_numbers_path(asset.symbol)

      expect(chart_anchors(response.body)).to be_empty
    end

    # D107: price lines do not widen the scale, so a cost outside the window
    # lands past the edge of the pane — drawn, and invisible, and unexplained.
    it "withholds the line and says so when the cost is outside this window" do
      hold(avg_cost: 40)
      with_closes

      get market_asset_numbers_path(asset.symbol)

      expect(chart_anchors(response.body)).to be_empty
      expect(response.body).to include(
        I18n.t("market.precio.anclas.costo_fuera",
               value: ActionController::Base.helpers.strip_tags(
                 ApplicationController.helpers.format_currency_mx(40, currency: "USD")))
      )
    end

    it "says nothing about a cost that is inside the window" do
      hold(avg_cost: 100)
      with_closes

      get market_asset_numbers_path(asset.symbol)

      expect(response.body).not_to include(I18n.t("market.precio.anclas.costo_fuera", value: ""))
    end
  end
end
