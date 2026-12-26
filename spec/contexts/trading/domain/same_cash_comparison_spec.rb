require "rails_helper"

RSpec.describe Trading::Domain::SameCashComparison do
  let(:user) { create(:user, preferred_currency: "USD") }
  let(:portfolio) { user.portfolio || create(:portfolio, user: user) }
  let(:stock) { create(:asset, :stock, symbol: "TSLA", currency: "USD") }
  let(:spy) { create(:asset, :etf, symbol: "SPY", currency: "USD") }

  def spy_close(price, days_ago:) = create(:asset_price_history, asset: spy, date: days_ago.days.ago.to_date, close: price)

  def trade(side, shares, price, days_ago:, asset: stock, **rest)
    create(:trade, portfolio: portfolio, asset: asset, side: side, shares: shares, price_per_share: price,
                   currency: asset.currency, executed_at: days_ago.days.ago, **rest)
  end

  def compare(market_value, currency: "USD")
    described_class.call(portfolio: portfolio, currency: currency, market_value: market_value)
  end

  it "puts every purchase into SPY at the close of its own day" do
    spy_close(100, days_ago: 60)
    spy_close(200, days_ago: 30)
    spy_close(300, days_ago: 0)
    trade(:buy, 10, 10, days_ago: 60)
    trade(:buy, 10, 20, days_ago: 30)

    result = compare(500)

    expect(result.benchmark).to eq(600)
    expect(result.difference).to eq(-100)
  end

  it "takes a sale out of SPY on the day it was sold" do
    spy_close(100, days_ago: 60)
    spy_close(200, days_ago: 30)
    spy_close(200, days_ago: 0)
    trade(:buy, 10, 10, days_ago: 60)
    trade(:sell, 5, 20, days_ago: 30)

    expect(compare(100).benchmark).to eq(100)
  end

  it "ignores a discarded trade" do
    spy_close(100, days_ago: 60)
    spy_close(100, days_ago: 0)
    trade(:buy, 10, 10, days_ago: 60)
    trade(:buy, 50, 10, days_ago: 60, discarded_at: Time.current)

    expect(compare(100).benchmark).to eq(100)
  end

  it "changes pesos to dollars at the rate of the purchase, and back at today's" do
    walmex = create(:asset, :stock, symbol: "WALMEX", currency: "MXN")
    FxRateHistory.create!(base_currency: "USD", quote_currency: "MXN", rate_date: 60.days.ago.to_date, rate: 20)
    create(:fx_rate, base_currency: "USD", quote_currency: "MXN", rate: 18)
    spy_close(100, days_ago: 60)
    spy_close(200, days_ago: 0)
    trade(:buy, 100, 20, days_ago: 60, asset: walmex, fx_rate_at_execution: 1)

    # 2,000 MXN / 20 = 100 USD, doubled in SPY, at 18 pesos each.
    expect(compare(2_500, currency: "MXN").benchmark).to eq(3_600)
  end

  it "names the first purchase SPY has no close for, instead of a figure" do
    spy_close(100, days_ago: 30)
    spy_close(100, days_ago: 0)
    trade(:buy, 10, 10, days_ago: 60)
    trade(:buy, 10, 10, days_ago: 30)

    result = compare(200)

    expect(result).not_to be_available
    expect(result.missing_on).to eq(60.days.ago.to_date)
    expect(result.benchmark).to be_nil
  end

  it "is unavailable when SPY has no recent close" do
    spy_close(100, days_ago: 60)
    trade(:buy, 10, 10, days_ago: 60)

    expect(compare(200).missing_on).to eq(Date.current)
  end

  it "says nothing when nothing was bought" do
    expect(compare(0)).to be_nil
  end

  it "says so when more was taken out than SPY would still hold" do
    spy_close(100, days_ago: 60)
    spy_close(100, days_ago: 0)
    trade(:buy, 10, 10, days_ago: 60)
    trade(:sell, 10, 50, days_ago: 0)

    expect(compare(0)).to have_attributes(available?: false, ran_out: true, missing_on: nil)
  end
end
