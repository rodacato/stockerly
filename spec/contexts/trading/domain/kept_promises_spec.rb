require "rails_helper"

RSpec.describe Trading::Domain::KeptPromises do
  let(:portfolio) { create(:portfolio) }
  let(:asset) { create(:asset, symbol: "AAPL", currency: "USD", current_price: 250) }
  let!(:plan) { create(:decision, portfolio: portfolio, asset: asset, kind: :buy, amount: 1_000) }

  def kept_with(shares:, price:, currency:)
    line = Trading::Domain::ImportLines::Line.new(asset: asset, side: "buy", shares: shares.to_d, price: price.to_d, currency: currency, on: LocalDay.today, note: nil)
    described_class.new(portfolio, [ line ]).all
  end

  it "does not take pesos for dollars" do
    FxRateHistory.record(base: "USD", quote: "MXN", date: 1.day.ago.to_date, rate: 18)

    expect(kept_with(shares: 1, price: 4_500, currency: "MXN")).to be_empty
    expect(kept_with(shares: 3, price: 4_500, currency: "MXN")).to eq([ plan ])
  end

  it "leaves the plan open without a rate for that day" do
    expect(kept_with(shares: 100, price: 4_500, currency: "MXN")).to be_empty
    expect(kept_with(shares: 2, price: 250, currency: "USD")).to eq([ plan ])
  end
end
