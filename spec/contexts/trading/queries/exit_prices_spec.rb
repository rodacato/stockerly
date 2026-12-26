require "rails_helper"

RSpec.describe Trading::Queries::ExitPrices do
  let(:portfolio) { create(:portfolio) }
  let(:asset) { create(:asset, symbol: "NVDA") }

  before { create(:exit_price, portfolio: portfolio, asset: asset, price: 120) }

  it "hands over the exits of what is held as plain data" do
    create(:position, portfolio: portfolio, asset: asset)

    expect(described_class.call(portfolio: portfolio)).to match([ a_hash_including(symbol: "NVDA", side: :below, price: 120, currency: "USD") ])
  end

  it "leaves out what is no longer held" do
    create(:position, :closed, portfolio: portfolio, asset: asset)

    expect(described_class.call(portfolio: portfolio)).to be_empty
  end
end
