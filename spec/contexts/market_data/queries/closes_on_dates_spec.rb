require "rails_helper"

RSpec.describe MarketData::Queries::ClosesOnDates do
  let(:spy) { create(:asset, :etf, symbol: "SPY", currency: "USD") }

  def close(price, on:) = create(:asset_price_history, asset: spy, date: on, close: price)

  it "answers each date with its own close" do
    close(500, on: Date.new(2026, 3, 2))
    close(510, on: Date.new(2026, 3, 3))

    closes = described_class.call(symbol: "SPY", dates: [ Date.new(2026, 3, 2), Date.new(2026, 3, 3) ])

    expect(closes).to eq(Date.new(2026, 3, 2) => 500, Date.new(2026, 3, 3) => 510)
  end

  it "reads a weekend from the last close before it" do
    close(500, on: Date.new(2026, 3, 6))
    close(520, on: Date.new(2026, 3, 9))

    expect(described_class.call(symbol: "SPY", dates: [ Date.new(2026, 3, 8) ])).to eq(Date.new(2026, 3, 8) => 500)
  end

  it "leaves out a date whose last close is too old to stand for it" do
    close(500, on: Date.new(2026, 2, 1))

    expect(described_class.call(symbol: "SPY", dates: [ Date.new(2026, 3, 2) ])).to eq({})
  end

  it "is empty for a symbol the instance does not know" do
    expect(described_class.call(symbol: "SPY", dates: [ Date.current ])).to eq({})
  end

  it "reads every date in a fixed number of queries" do
    dates = (1..20).map { |n| Date.new(2026, 3, n) }
    dates.each { |date| close(500, on: date) }

    queries = 0
    counter = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { described_class.call(symbol: "SPY", dates: dates) }

    expect(queries).to be <= 2
  end
end
