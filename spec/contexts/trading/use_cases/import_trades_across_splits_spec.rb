require "rails_helper"

RSpec.describe Trading::UseCases::ImportTrades, "with trades from before a split" do
  let(:user) { create(:user, preferred_currency: "USD") }
  let!(:portfolio) { create(:portfolio, user: user) }
  let!(:asset) { create(:asset, :stock, symbol: "NVDA", currency: "USD", current_price: 100) }
  let(:split_on) { 1.week.ago.to_date }

  before do
    [ 30, 20, 2 ].each { |days| FxRateHistory.record(base: "USD", quote: "MXN", date: days.days.ago.to_date, rate: 18) }
    Trading::Handlers::AdjustPositionsOnSplit.call(asset_id: asset.id, ex_date: split_on, ratio_from: 1, ratio_to: 10)
  end

  def import(*rows)
    rows = rows.map { |side, shares, price, days, splits| { asset_symbol: "NVDA", side: side, shares: shares, price_per_share: price, currency: "USD", executed_at: days.days.ago.to_date.iso8601, splits_applied: splits } }
    described_class.call(user: user.reload, rows: rows, dry_run: false)
  end

  it "states them in today's shares, also those of a later file" do
    import([ "buy", "10", "1000", 30 ])
    import([ "buy", "10", "900", 20 ])

    expect(portfolio.positions.sole).to have_attributes(shares: 200, avg_cost: 95)
  end

  it "keeps open what a sale after the split leaves, and does not take it for overselling" do
    import([ "buy", "10", "1000", 30 ], [ "sell", "50", "100", 2 ])

    expect(portfolio.positions.sole).to have_attributes(shares: 50, status: "open")
  end

  it "knows a trade he has although the file rounds the price of its day to cents" do
    position = create(:position, portfolio: portfolio, asset: asset, shares: 1_000, avg_cost: 123.4568)
    create(:trade, portfolio: portfolio, asset: asset, position: position, side: :buy, shares: 1_000, price_per_share: 123.4568, currency: "USD", external_id: "order-1", executed_at: 30.days.ago.to_date)
    row = { asset_symbol: "NVDA", side: "buy", shares: "100", price_per_share: "1234.57", currency: "USD", executed_at: 30.days.ago.to_date.iso8601 }

    expect(described_class.call(user: user, rows: [ row ]).value![:lines].sole.note).to eq(:repeated)
  end

  it "knows an order he typed as one though the file rounds the price of each part" do
    position = create(:position, portfolio: portfolio, asset: asset, shares: 10_000, avg_cost: 123.4568)
    create(:trade, portfolio: portfolio, asset: asset, position: position, side: :buy, shares: 10_000, price_per_share: 123.4568, currency: "USD", executed_at: 30.days.ago.to_date)
    rows = %w[400 300 300].map { |shares| { asset_symbol: "NVDA", side: "buy", shares: shares, price_per_share: "1234.57", currency: "USD", executed_at: 30.days.ago.to_date.iso8601 } }

    expect(described_class.call(user: user, rows: rows).value![:lines].map(&:note)).to all(eq(:part))
  end

  it "knows one typed with another day though a reverse split made its cents larger" do
    Trading::Handlers::AdjustPositionsOnSplit.call(asset_id: asset.id, ex_date: split_on + 1, ratio_from: 100, ratio_to: 1)
    position = create(:position, portfolio: portfolio, asset: asset, shares: 10, avg_cost: 123.44)
    create(:trade, portfolio: portfolio, asset: asset, position: position, side: :buy, shares: 10, price_per_share: 123.44, currency: "USD", executed_at: 21.days.ago.to_date)
    row = { asset_symbol: "NVDA", side: "buy", shares: "100", price_per_share: "12.34", currency: "USD", executed_at: 20.days.ago.to_date.iso8601 }

    expect(described_class.call(user: user, rows: [ row ]).value![:lines].sole.note).to eq(:other_day)
  end

  it "knows it too in a row that already carries that split" do
    Trading::Handlers::AdjustPositionsOnSplit.call(asset_id: asset.id, ex_date: split_on + 1, ratio_from: 1_000, ratio_to: 1)
    position = create(:position, portfolio: portfolio, asset: asset, shares: 10, avg_cost: 1_234.49)
    create(:trade, portfolio: portfolio, asset: asset, position: position, side: :buy, shares: 10, price_per_share: 1_234.49, currency: "USD", executed_at: 21.days.ago.to_date)
    row = { asset_symbol: "NVDA", side: "buy", shares: "10", price_per_share: "1234", currency: "USD", executed_at: 20.days.ago.to_date.iso8601,
            splits_applied: "#{split_on.iso8601} 1:10; #{(split_on + 1).iso8601} 1000:1" }

    expect(described_class.call(user: user, rows: [ row ]).value![:lines].sole.note).to eq(:other_day)
  end

  it "values the past again from the oldest trade that a split named in the file restated" do
    named = 3.days.ago.to_date
    closed = create(:position, portfolio: portfolio, asset: asset, shares: 0, avg_cost: 100, status: :closed, opened_at: 30.days.ago, closed_at: 25.days.ago)
    [ [ :buy, 30 ], [ :sell, 25 ] ].each { |side, days| create(:trade, portfolio: portfolio, asset: asset, position: closed, side: side, shares: 10, price_per_share: 100, currency: "USD", executed_at: days.days.ago.to_date) }
    portfolio.update!(inception_date: 30.days.ago.to_date)
    create(:asset_price_history, asset: asset, date: 30.days.ago.to_date, close: 50, fetched_at: Time.current)
    snapshot = create(:portfolio_snapshot, portfolio: portfolio, date: 28.days.ago.to_date, currency: "USD", total_value: 1)
    import([ "buy", "20", "50", 20, "#{split_on.iso8601} 1:10; #{named.iso8601} 1:2" ])

    expect(snapshot.reload).to have_attributes(outdated: false, total_value: 1_000)
  end

  it "leaves alone a row that already carries the split" do
    import([ "buy", "100", "100", 30, "#{split_on.iso8601} 1:10" ])

    expect(portfolio.positions.sole.shares).to eq(100)
  end

  it "gives a row that carries an earlier split only the one that came later" do
    earlier = 25.days.ago.to_date
    Trading::Handlers::AdjustPositionsOnSplit.call(asset_id: asset.id, ex_date: earlier, ratio_from: 1, ratio_to: 2)
    import([ "buy", "20", "500", 30, "#{earlier.iso8601} 1:2" ], [ "buy", "10", "900", 20 ])

    expect(portfolio.positions.sole.shares).to eq(300)
  end
end
