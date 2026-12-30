require "rails_helper"

RSpec.describe Trading::Domain::SplitAdjuster do
  let(:asset) { create(:asset, :stock) }
  let(:portfolio) { create(:portfolio) }
  let(:ex_date) { 1.week.ago.to_date }

  def adjuster(ratio_from: 1, ratio_to: 4, on: ex_date)
    described_class.new(asset_id: asset.id, ex_date: on, ratio_from: ratio_from, ratio_to: ratio_to)
  end

  # A healthy position agrees with its trades, so the fixtures state both.
  def position_for(shares:, avg_cost:, opened_at: 2.months.ago, status: :open)
    create(:position, portfolio: portfolio, asset: asset, shares: shares,
                      avg_cost: avg_cost, status: status, opened_at: opened_at)
  end

  def buy(position, shares:, price:, on:)
    create(:trade, portfolio: portfolio, asset: asset, position: position,
                   side: :buy, shares: shares, price_per_share: price, executed_at: on)
  end

  describe "a split the position was held through" do
    let!(:position) { position_for(shares: 100, avg_cost: 200.0) }
    let!(:trade) { buy(position, shares: 100, price: 200.0, on: 2.months.ago) }

    it "rewrites the trade into post-split terms" do
      adjuster.adjust!

      trade.reload
      expect(trade.shares).to eq(400)
      expect(trade.price_per_share).to eq(50.0)
    end

    it "re-derives the position from the rewritten trade" do
      adjuster.adjust!

      position.reload
      expect(position.shares).to eq(400)
      expect(position.avg_cost).to eq(50.0)
    end

    it "leaves the cost basis untouched" do
      expect { adjuster.adjust! }
        .not_to(change { position.reload.shares * position.avg_cost })
    end
  end

  describe "the past values of the portfolio" do
    let(:position) { position_for(shares: 100, avg_cost: 200.0) }
    let!(:snapshot) { create(:portfolio_snapshot, portfolio: portfolio, date: 1.month.ago.to_date) }

    it "are worked out again when the trade was noted after the split" do
      buy(position, shares: 100, price: 200.0, on: 2.months.ago)
      expect { adjuster.adjust! }.to change { snapshot.reload.outdated }.from(false).to(true)
    end

    it "stay when it was noted before" do
      buy(position, shares: 100, price: 200.0, on: 2.months.ago).update!(created_at: 2.months.ago)
      expect { adjuster.adjust! }.not_to(change { snapshot.reload.outdated })
    end
  end

  describe "the exit prices of the holding" do
    it "moves both into post-split terms once, even if the job runs twice" do
      below = create(:exit_price, portfolio: portfolio, asset: asset, price: 120, set_at: 1.month.ago)
      above = create(:exit_price, portfolio: portfolio, asset: asset, side: "above", price: 200, set_at: 1.month.ago)

      2.times { adjuster(ratio_to: 2).adjust! }

      expect([ below, above ].map { |exit_price| exit_price.reload.price }).to eq([ 60, 100 ])
    end

    it "takes back a crossing that was only the split" do
      false_alarm = create(:exit_price, portfolio: portfolio, asset: asset, price: 900, set_at: 1.month.ago, crossed_at: 1.day.ago, crossed_price: 500)
      real = create(:exit_price, portfolio: create(:portfolio), asset: asset, price: 900, set_at: 1.month.ago, crossed_at: 1.day.ago, crossed_price: 400)

      adjuster(ratio_to: 2).adjust!

      expect(false_alarm.reload.crossed_at).to be_nil
      expect(real.reload.crossed_at).to be_present
    end

    it "leaves alone an exit written after the split" do
      exit_price = create(:exit_price, portfolio: portfolio, asset: asset, price: 60, set_at: 1.day.ago)

      adjuster(ratio_to: 2).adjust!

      expect(exit_price.reload.price).to eq(60)
    end
  end

  # Back-applying a historical split to shares bought after it inflates the
  # position without touching its trades, and the portfolio with it.
  describe "a split that happened before the position existed" do
    let!(:position) { position_for(shares: 10, avg_cost: 300.0, opened_at: 2.days.ago) }
    let!(:trade) { buy(position, shares: 10, price: 300.0, on: 2.days.ago) }

    it "leaves the position alone" do
      adjuster.adjust!

      position.reload
      expect(position.shares).to eq(10)
      expect(position.avg_cost).to eq(300.0)
    end

    it "leaves the post-split trade alone" do
      adjuster.adjust!

      trade.reload
      expect(trade.shares).to eq(10)
      expect(trade.price_per_share).to eq(300.0)
    end

    it "still records that the split landed" do
      expect { adjuster.adjust! }
        .to change { SplitAdjustment.where(asset_id: asset.id).count }.from(0).to(1)
    end
  end

  describe "a position holding shares from both sides of the split" do
    let!(:position) { position_for(shares: 20, avg_cost: 200.0) }

    before do
      buy(position, shares: 10, price: 200.0, on: 2.months.ago)
      buy(position, shares: 10, price: 50.0, on: 2.days.ago)
    end

    it "scales only the shares bought before the ex-date" do
      adjuster.adjust!

      expect(position.reload.shares).to eq(50)
    end
  end

  describe "splits that land together" do
    let!(:position) { position_for(shares: 100, avg_cost: 200.0) }

    before { buy(position, shares: 100, price: 200.0, on: 2.months.ago) }

    it "composes rather than overwriting" do
      adjuster(ratio_to: 4).adjust!
      adjuster(ratio_to: 10, on: ex_date - 1.day).adjust!

      expect(position.reload.shares).to eq(4000)
    end
  end

  describe "shares entered without a trade history" do
    it "scales what was already held before the ex-date" do
      position = position_for(shares: 100, avg_cost: 200.0, opened_at: 2.months.ago)

      adjuster.adjust!

      position.reload
      expect(position.shares).to eq(400)
      expect(position.avg_cost).to eq(50.0)
    end

    it "leaves alone what was acquired after it" do
      position = position_for(shares: 100, avg_cost: 200.0, opened_at: 2.days.ago)

      adjuster.adjust!

      expect(position.reload.shares).to eq(100)
    end
  end

  describe "closed positions" do
    it "re-derives them without reopening or restamping them" do
      closed = position_for(shares: 0, avg_cost: 200.0, status: :closed)
      closed.update!(closed_at: 1.month.ago)
      buy(closed, shares: 100, price: 200.0, on: 2.months.ago)
      create(:trade, portfolio: portfolio, asset: asset, position: closed,
                     side: :sell, shares: 100, price_per_share: 220.0, executed_at: 6.weeks.ago)

      expect { adjuster.adjust! }.not_to(change { closed.reload.closed_at })

      expect(closed.status).to eq("closed")
      expect(closed.avg_cost).to eq(50.0)
    end
  end

  describe "applying twice" do
    let!(:position) { position_for(shares: 100, avg_cost: 200.0) }
    let!(:trade) { buy(position, shares: 100, price: 200.0, on: 2.months.ago) }

    it "leaves the same numbers as applying once" do
      adjuster.adjust!
      adjuster.adjust!

      position.reload
      expect(position.shares).to eq(400)
      expect(position.avg_cost).to eq(50.0)
    end

    it "does not touch trades on the second pass" do
      adjuster.adjust!
      adjuster.adjust!

      expect(trade.reload.shares).to eq(400)
      expect(trade.price_per_share).to eq(50.0)
    end
  end

  describe "when the adjustment fails partway" do
    let!(:position) { position_for(shares: 100, avg_cost: 200.0) }

    before { buy(position, shares: 100, price: 200.0, on: 2.months.ago) }

    it "rolls back the rewrites it had already made" do
      allow(Position).to receive(:where).and_raise(ActiveRecord::StatementInvalid, "boom")

      expect { adjuster.adjust! }.to raise_error(ActiveRecord::StatementInvalid)

      expect(position.reload.shares).to eq(100)
      expect(SplitAdjustment.count).to eq(0)
    end
  end

  describe "the ex-date as a job payload round-trips it" do
    let!(:position) { position_for(shares: 100, avg_cost: 200.0) }

    before { buy(position, shares: 100, price: 200.0, on: 2.months.ago) }

    it "accepts a string" do
      described_class.new(asset_id: asset.id, ex_date: ex_date.iso8601, ratio_from: 1, ratio_to: 4).adjust!

      expect(position.reload.shares).to eq(400)
    end
  end

  # F2.10: a 1-for-3 reverse split rounds each leg to the column's scale, so a
  # position sold out reads a residue below zero; it is closed, not refused.
  describe "a reverse split over a position that was sold out" do
    let!(:position) { position_for(shares: 0, avg_cost: 10.0, status: :closed) }

    before do
      buy(position, shares: 1, price: 3.0, on: 3.months.ago)
      buy(position, shares: 1, price: 4.0, on: 2.months.ago)
      create(:trade, portfolio: portfolio, asset: asset, position: position, side: :sell, shares: 2,
                     price_per_share: 5.0, executed_at: 1.month.ago)
    end

    it "applies, and leaves the position at zero" do
      expect { adjuster(ratio_from: 3, ratio_to: 1).adjust! }.to change(SplitAdjustment, :count).by(1)
      expect(position.reload.shares).to eq(0)
    end
  end

  it "rewrites the exit of a purchase confirmed before the split was known" do
    purchase = create(:decision, portfolio: portfolio, asset: asset, kind: :buy, amount: 200, price: 1000, exit_side: "below", exit_price: 900, created_at: 1.month.ago)
    Trading::UseCases::SettleDecision.call(portfolio: portfolio, decision_id: purchase.id)

    adjuster(ratio_to: 10).adjust!
    expect(portfolio.exit_prices.sole.price).to eq(90)

    Trading::UseCases::SettleDecision.call(portfolio: portfolio, decision_id: purchase.id, done: false)
    expect(portfolio.exit_prices.reload).to be_empty
  end

  it "rewrites the exits a closed position would give back" do
    position = position_for(shares: 10, avg_cost: 1000)
    create(:exit_price, portfolio: portfolio, asset: asset, price: 900, set_at: 1.month.ago)
    position.update!(status: :closed)

    adjuster(ratio_to: 10).adjust!
    position.reload.update!(status: :open)
    expect(portfolio.exit_prices.sole.price).to eq(90)
  end

  it "rewrites the exits a purchase or a made sale would bring back" do
    memory = { side: "below", price: "900", set_at: 1.month.ago, crossed_at: nil, crossed_price: nil, snoozed_until: nil }
    purchase = create(:decision, portfolio: portfolio, asset: asset, kind: :buy, amount: 200, price: 1000, exit_side: "below", exit_price: 900, created_at: 1.month.ago)
    sale = create(:decision, portfolio: portfolio, asset: asset, kind: :sell, part: "all", settled_at: 1.month.ago, released_exits: [ memory ], created_at: 1.month.ago)

    adjuster(ratio_to: 10).adjust!

    expect(purchase.reload).to have_attributes(exit_price: 90, price: 100, amount: 200)
    expect(sale.reload.released_exits.sole["price"].to_d).to eq(90)
  end
end
