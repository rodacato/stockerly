require "rails_helper"

RSpec.describe Trading::Domain::SameMoneyElsewhere do
  let(:portfolio) { create(:portfolio) }
  let(:nvda) { create(:asset, symbol: "NVDA", current_price: 120) }
  let(:spy) { create(:asset, :etf, symbol: "SPY", current_price: 550) }
  let(:bought) { 56.days.ago.to_date }
  let(:sold) { 28.days.ago.to_date }

  before do
    create(:fx_rate, base_currency: "USD", quote_currency: "MXN", rate: 18)
    position = create(:position, portfolio: portfolio, asset: nvda, shares: 5, avg_cost: 100)
    { buy: [ 10, 100, bought ], sell: [ 5, 110, sold ] }.each do |side, (shares, price, on)|
      create(:trade, portfolio: portfolio, asset: nvda, position: position, side: side, shares: shares, price_per_share: price,
                     currency: "USD", fx_rate_at_execution: 20, executed_at: on.noon)
    end
    [ bought, sold ].each { |on| FxRateHistory.create!(base_currency: "USD", quote_currency: "MXN", rate_date: on, rate: 20) }
  end

  def spy_closes(closes) = closes.each { |date, close| AssetPriceHistory.create!(asset: spy, date: date, interval: "1d", close: close, source: "t") }
  def rows = described_class.call(portfolio: portfolio).index_by(&:place)

  it "puts the same money in and out on the same days, in pesos" do
    spy_closes(bought => 500, sold => 550, Date.current => 600)
    CetesRateHistory.record(term: "28", date: bought - 3, rate: 9)
    put_in = (10 * 100 * 20) - (5 * 110 * 20)

    expect(rows[:mine_with_sales].gain).to eq((5 * 120 * 18) - put_in)
    expect(rows[:index].gain).to eq((((1000 / 500.0) - (550 / 550.0)) * 600 * 18) - put_in)
    month = 1 + (0.09 * 28 / 360)
    expect(rows[:cetes].gain).to be_within(0.01).of((20_000 * month * month) - (11_000 * month) - put_in)
  end

  it "names the day a price or a rate is missing, and gives no figure" do
    spy_closes(bought => 500, Date.current => 600)
    CetesRateHistory.record(term: "28", date: sold, rate: 9)

    expect(rows[:index]).to have_attributes(gain: nil, missing_on: sold)
    expect(rows[:cetes]).to have_attributes(gain: nil, missing_on: bought)
    expect(rows[:mine_with_sales].gain).to be_present
  end
end
