require "rails_helper"

RSpec.describe Trading::Handlers::AdjustPositionsOnSplit do
  let(:facts) { { asset_id: 7, ex_date: Date.new(2026, 2, 15), ratio_from: 1, ratio_to: 4 } }

  describe ".async?" do
    it "returns true" do
      expect(described_class.async?).to be true
    end
  end

  describe ".call" do
    it "invokes Trading::Domain::SplitAdjuster with the event's facts" do
      adjuster = instance_double(Trading::Domain::SplitAdjuster, adjust!: nil)
      allow(Trading::Domain::SplitAdjuster).to receive(:new).with(**facts).and_return(adjuster)

      described_class.call(facts)

      expect(adjuster).to have_received(:adjust!)
    end

    it "reads the facts off a published event too" do
      adjuster = instance_double(Trading::Domain::SplitAdjuster, adjust!: nil)
      allow(Trading::Domain::SplitAdjuster).to receive(:new).with(**facts).and_return(adjuster)

      described_class.call(Trading::Events::SplitDetected.new(**facts))

      expect(adjuster).to have_received(:adjust!)
    end

    # What a job enqueued before the event changed shape looks like on arrival.
    it "does nothing when the payload carries no facts" do
      allow(Trading::Domain::SplitAdjuster).to receive(:new)

      described_class.call(stock_split_id: 5)

      expect(Trading::Domain::SplitAdjuster).not_to have_received(:new)
    end
  end

  it "values again at once the days of a purchase noted after the split" do
    split_on = Date.current - 7
    day = split_on - 7
    asset = create(:asset, :stock, currency: "USD")
    portfolio = create(:portfolio, user: create(:user, preferred_currency: "USD"), inception_date: day - 7)
    position = create(:position, portfolio: portfolio, asset: asset, shares: 10, avg_cost: 1_000, opened_at: day)
    create(:trade, portfolio: portfolio, asset: asset, position: position, side: :buy, shares: 10, price_per_share: 1_000, currency: "USD", executed_at: day)
    create(:stock_split, asset: asset, ex_date: split_on, ratio_from: 1, ratio_to: 10)
    create(:asset_price_history, asset: asset, date: day, close: 1_000, fetched_at: day)
    snapshot = create(:portfolio_snapshot, portfolio: portfolio, date: day, currency: "USD", total_value: 1_000)

    described_class.call(asset_id: asset.id, ex_date: split_on, ratio_from: 1, ratio_to: 10)

    expect(snapshot.reload).to have_attributes(total_value: 10_000, outdated: false)
  end
end
