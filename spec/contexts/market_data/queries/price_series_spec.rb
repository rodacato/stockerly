require "rails_helper"

RSpec.describe MarketData::Queries::PriceSeries do
  let(:asset) { create(:asset, symbol: "AAPL") }

  def bar(days_ago, close:, interval: "1d", volume: 1_000)
    create(:asset_price_history, asset: asset, date: days_ago.days.ago.to_date,
                                 close: close, interval: interval, volume: volume)
  end

  describe "#all" do
    it "returns rows oldest first" do
      bar(1, close: 102)
      bar(3, close: 100)

      expect(described_class.for(asset).all.map(&:close)).to eq([ 100, 102 ].map(&:to_d))
    end

    # The unique index grew to include interval so an intraday series can live
    # beside a daily one; a daily read must not pick the intraday rows up.
    it "does not mix intervals" do
      bar(1, close: 102)
      bar(1, close: 999, interval: "5m")

      expect(described_class.for(asset).all.map(&:close)).to eq([ 102.to_d ])
      expect(described_class.for(asset, interval: "5m").all.map(&:close)).to eq([ 999.to_d ])
    end
  end

  describe "#latest" do
    it "returns the last rows in chronological order" do
      bar(1, close: 103)
      bar(2, close: 102)
      bar(5, close: 100)

      expect(described_class.for(asset).latest(2).map(&:close)).to eq([ 102, 103 ].map(&:to_d))
    end

    # An eager-loaded detail page should not pay for a second query.
    it "uses the association when it is already loaded" do
      bar(1, close: 103)
      bar(2, close: 102)
      loaded = Asset.includes(:asset_price_histories, :stock_splits).find(asset.id)

      queries = 0
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |_, _, _, _, payload|
        queries += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ])
      end

      result = described_class.for(loaded).latest(2)
      ActiveSupport::Notifications.unsubscribe(subscriber)

      expect(result.map(&:close)).to eq([ 102, 103 ].map(&:to_d))
      expect(queries).to eq(0)
    end
  end

  describe "#since and #between" do
    it "bounds the range inclusively" do
      bar(1, close: 103)
      bar(10, close: 100)

      expect(described_class.for(asset).since(5.days.ago.to_date).map(&:close)).to eq([ 103.to_d ])
      expect(described_class.for(asset).between(20.days.ago.to_date, Date.current).size).to eq(2)
    end
  end

  describe "#average_volume" do
    it "averages only the window asked for" do
      bar(1, close: 103, volume: 200)
      bar(3, close: 102, volume: 400)
      bar(60, close: 100, volume: 10_000)

      expect(described_class.for(asset).average_volume(30)).to eq(300)
    end

    it "returns zero rather than nil when there is nothing to average" do
      expect(described_class.for(asset).average_volume(30)).to eq(0)
    end

    # Today's volume is a running total, so averaging it against whole days
    # drags the mean down by however early in the session the read happens.
    it "leaves today out, because its volume is still accumulating" do
      bar(1, close: 100, volume: 1_000)
      bar(0, close: 100, volume: 5)

      expect(described_class.for(asset).average_volume(30)).to eq(1_000)
    end
  end

  describe ".closed_volumes" do
    it "drops today's running total and keeps the closed days" do
      rows = [ bar(2, close: 100, volume: 900), bar(1, close: 100, volume: 1_100), bar(0, close: 100, volume: 7) ]

      expect(described_class.closed_volumes(rows)).to eq([ 900, 1_100 ])
    end

    it "is empty when nothing has closed yet" do
      expect(described_class.closed_volumes([ bar(0, close: 100, volume: 7) ])).to be_empty
    end
  end

  describe ".closed_bars" do
    def ohlc(days_ago, high:, low:, close:)
      create(:asset_price_history, asset: asset, date: days_ago.days.ago.to_date,
                                   high: high, low: low, close: close, interval: "1d")
    end

    it "drops today's bar, whose high and low are still widening" do
      rows = [ ohlc(2, high: 11, low: 9, close: 10), ohlc(1, high: 12, low: 10, close: 11),
               ohlc(0, high: 99, low: 98, close: 98) ]

      expect(described_class.closed_bars(rows)).to eq([
        { high: 11.0, low: 9.0, close: 10.0 }, { high: 12.0, low: 10.0, close: 11.0 }
      ])
    end

    # DataBursatil reports a close and nothing else, and a range with no high
    # is not a narrower range — it is no reading at all.
    it "drops a bar missing either side of its range rather than half-reading it" do
      rows = [ ohlc(3, high: 11, low: 9, close: 10), ohlc(2, high: nil, low: 9, close: 10),
               ohlc(1, high: 11, low: nil, close: 10) ]

      expect(described_class.closed_bars(rows).size).to eq(1)
    end
  end

  describe "#closed" do
    it "stops at yesterday" do
      bar(1, close: 102)
      bar(0, close: 999)

      expect(described_class.for(asset).closed.map(&:close)).to eq([ 102.to_d ])
    end

    it "is empty when the only bar is today's" do
      bar(0, close: 999)

      expect(described_class.for(asset).closed).to be_empty
    end
  end

  describe "#closes_by_date" do
    it "maps date to close" do
      bar(1, close: 103)

      expect(described_class.for(asset).closes_by_date).to eq({ 1.day.ago.to_date => 103.to_d })
    end
  end

  describe "around a split" do
    before do
      create(:stock_split, asset: asset, ex_date: 2.days.ago.to_date, ratio_from: 1, ratio_to: 10)
      [ [ 4, 1_000, 4 ], [ 3, 101, 1 ], [ 1, 102, 1 ] ].each do |date, close, stored|
        create(:asset_price_history, asset: asset, date: date.days.ago.to_date, close: close, high: close, volume: 5, fetched_at: stored.days.ago)
      end
    end

    it "gives today's shares, touching only what was stored before it" do
      expect(described_class.for(asset).closes_by_date.values).to eq([ 100, 101, 102 ])
      expect(described_class.for(asset).latest(3)).to match([ have_attributes(close: 100, high: 100, volume: 50), have_attributes(close: 101, volume: 5), have_attributes(close: 102) ])
    end

    it "gives the bars of the chart in the same shares as its indicators" do
      expect(described_class.for(asset).bars.map(&:close)).to eq([ 100, 101, 102 ])
      expect(described_class.for(asset).bars(from: 3.days.ago.to_date).map(&:close)).to eq([ 101, 102 ])
    end

    it "says the same with the rows already loaded, however many times it is read" do
      loaded = Asset.includes(:asset_price_histories).find(asset.id)

      2.times { expect(described_class.for(loaded).latest(3).map(&:close)).to eq([ 100, 101, 102 ]) }
      expect(described_class.for(loaded).closes_by_date.values).to eq([ 100, 101, 102 ])
    end
  end
end
