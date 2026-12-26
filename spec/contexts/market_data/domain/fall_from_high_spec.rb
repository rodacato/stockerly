require "rails_helper"

RSpec.describe MarketData::Domain::FallFromHigh do
  def band(price) = described_class.for(price: price, high: 100).band

  it "changes band at 3, 10 and 20 percent below the high" do
    expect([ 100, 97.01, 97, 90.01, 90, 80.01, 80, 40 ].map { |price| band(price) })
      .to eq(%i[near near mild mild sharp sharp deep deep])
  end

  it "reads a price above its high as no fall" do
    expect(described_class.for(price: 105, high: 100)).to have_attributes(percent: 0, band: :near)
  end

  it "says nothing without a price or a usable high" do
    expect(described_class.for(price: nil, high: 100)).to be_nil
    expect(described_class.for(price: 90, high: nil)).to be_nil
    expect(described_class.for(price: 90, high: 0)).to be_nil
  end
end
