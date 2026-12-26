require "rails_helper"

RSpec.describe MarketData::Queries::MarketFall do
  let(:index) { create(:market_index, symbol: "SPX") }

  def close(value, date) = create(:market_index_history, market_index: index, close_value: value, date: date)

  it "measures the last close against the highest of the year" do
    close(7_000, 13.months.ago.to_date)
    close(6_000, 3.months.ago.to_date)
    close(5_100, 1.day.ago.to_date)

    expect(described_class.call).to have_attributes(percent: 15, band: :sharp, as_of: 1.day.ago.to_date)
  end

  it "says nothing without a recent close" do
    expect(described_class.call).to be_nil

    close(6_000, 6.days.ago.to_date)
    expect(described_class.call).to be_nil
  end
end
