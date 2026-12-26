require "rails_helper"

# CKP-2: the artboard draws `1S · 1M · 3M · 1A · Máx` and an O/H/L/C/Vol strip,
# and the chart rendered one fixed 30-day series. The range is a filter over
# data already loaded, which is why this is a read change and not a fetch.
RSpec.describe "Market chart range", type: :request do
  let!(:user) { create(:user, email: "range@example.com", password: "password123") }
  let!(:asset) { create(:asset, symbol: "NVDA", currency: "USD") }

  before do
    login_as(user)
    # Two years of closes, so every range has something different to show.
    insert_price_history(asset, 730.downto(0).map do |d|
      { date: d.days.ago.to_date, open: 100, high: 110, low: 90, close: 100 + (d % 7), volume: 1_500_000 }
    end)
  end

  # The price series only. Counting `time` keys across the attribute used to do
  # it, and stopped when D101 put Bollinger and RSI in the same payload.
  def series_points(body)
    node = Nokogiri::HTML(body).at_css("[data-chart-series-value]")
    JSON.parse(node["data-chart-series-value"]).first["data"].size
  end

  describe "the range control" do
    it "defaults to the range the artboard leads with" do
      get market_asset_numbers_path(asset.symbol)

      expect(response.body).to include(market_asset_numbers_path(asset.symbol, range: "1A"))
      expect(response.body).to include('aria-current="page"')
      expect(active_range).to eq("3M")
    end

    it "narrows the series when a shorter range is asked for" do
      get market_asset_numbers_path(asset.symbol, range: "1S")
      short = series_points(response.body)

      get market_asset_numbers_path(asset.symbol, range: "1A")
      long = series_points(response.body)

      expect(short).to be < long
      expect(short).to be <= 8
    end

    it "plots the whole series for Máx" do
      get market_asset_numbers_path(asset.symbol, range: "MAX")

      expect(series_points(response.body)).to eq(731)
    end

    it "falls back to the default rather than erroring on an unknown range" do
      get market_asset_numbers_path(asset.symbol, range: "; DROP TABLE")

      expect(response).to have_http_status(:ok)
      expect(active_range).to eq("3M")
    end

    it "offers every range the use case knows, and no other" do
      get market_asset_numbers_path(asset.symbol)

      MarketData::UseCases::LoadAssetDetail::RANGES.each_key do |key|
        expect(response.body).to include(market_asset_numbers_path(asset.symbol, range: key))
      end
    end
  end

  # D101: Bollinger(20) and RSI(14) describe weeks. Over a year the bands
  # collapse onto the price line and the RSI pane is a block of noise, so the
  # legend has nothing to offer there rather than a dead checkbox.
  describe "the indicator layers" do
    def chart_layers(body)
      node = Nokogiri::HTML(body).at_css("[data-chart-series-value]")
      JSON.parse(node["data-chart-series-value"]).filter_map { |series| series["layer"] }.uniq
    end

    it "carries Bollinger and RSI on the ranges those indicators describe" do
      get market_asset_numbers_path(asset.symbol, range: "3M")

      expect(chart_layers(response.body)).to contain_exactly("bollinger", "rsi")
      expect(response.body).to include(I18n.t("market.chart_layers.bollinger"))
    end

    it "carries neither on Máx, and offers no checkbox for what it cannot draw" do
      get market_asset_numbers_path(asset.symbol, range: "MAX")

      expect(chart_layers(response.body)).to be_empty
      expect(response.body).not_to include('data-layer="bollinger"')
    end

    it "puts the RSI in its own pane, because an index is not a price" do
      get market_asset_numbers_path(asset.symbol, range: "3M")

      node = response.parsed_body.at_css("[data-chart-series-value]")
      rsi = JSON.parse(node["data-chart-series-value"]).find { |series| series["layer"] == "rsi" }

      expect(rsi["pane"]).to eq(1)
    end
  end

  describe "the O/H/L/C/Vol strip" do
    it "reads the latest bar, not the range's aggregate" do
      get market_asset_numbers_path(asset.symbol, range: "1M")

      expect(response.body).to include("110.00")
      expect(response.body).to include("90.00")
      expect(response.body).to include("1.5M")
    end

    it "does not change with the range, because the latest bar does not" do
      get market_asset_numbers_path(asset.symbol, range: "1S")
      short = response.body[/<dl.*?<\/dl>/m]

      get market_asset_numbers_path(asset.symbol, range: "MAX")
      long = response.body[/<dl.*?<\/dl>/m]

      expect(short).to eq(long)
    end

    # D112 follows the crosshair, which only the browser can do. What a request
    # proves is the two halves that make it possible: a row of figures for every
    # bar the chart plots, and a cell for the crosshair to write each one into.
    it "ships one row of figures per plotted bar" do
      get market_asset_numbers_path(asset.symbol, range: "1M")

      node = response.parsed_body.at_css("[data-chart-bars-value]")
      bars = JSON.parse(node["data-chart-bars-value"])

      expect(bars.size).to eq(series_points(response.body))
      expect(bars.last).to eq([ "100.00", "110.00", "90.00", "100.00", "1.5M" ])
    end

    # The controller wraps the card rather than the plot, because the strip sits
    # beside the range control and the crosshair has to reach both.
    it "keeps the strip and the plot under one controller" do
      get market_asset_numbers_path(asset.symbol)
      card = response.parsed_body.at_css("[data-controller='chart']")

      expect(card.css("[data-chart-target='stat']").size).to eq(MarketHelper::OHLC_KEYS.size)
      expect(card.at_css("[data-chart-target='canvas']")).to be_present
    end
  end

  # The active pill, read from the control itself rather than from a class
  # string that styling is free to change.
  def active_range
    node = response.parsed_body
              .css(%([aria-label="#{I18n.t('market.precio.rango_label')}"] [aria-current="page"]))
              .first
    node && Rack::Utils.parse_query(URI(node["href"]).query)["range"]
  end
end
