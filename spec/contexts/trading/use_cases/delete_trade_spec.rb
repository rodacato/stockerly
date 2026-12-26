require "rails_helper"

RSpec.describe Trading::UseCases::DeleteTrade do
  let(:user) { create(:user) }
  let!(:portfolio) { create(:portfolio, user: user) }
  let!(:asset) { create(:asset, :stock, symbol: "AAPL") }
  let!(:position) { create(:position, portfolio: portfolio, asset: asset, shares: 10.0, avg_cost: 150.0, status: :open) }
  let!(:trade) do
    create(:trade, portfolio: portfolio, asset: asset, position: position,
           side: :buy, shares: 10.0, price_per_share: 150.0, total_amount: 1500.0,
           executed_at: 5.days.ago)
  end

  describe "successful soft delete" do
    it "sets discarded_at on the trade" do
      result = described_class.call(user: user, trade_id: trade.id)

      expect(result).to be_success
      trade.reload
      expect(trade.discarded?).to be true
      expect(trade.discarded_at).to be_within(5.seconds).of(Time.current)
    end

    it "recalculates position to zero shares and closes it" do
      result = described_class.call(user: user, trade_id: trade.id)

      expect(result).to be_success
      position.reload
      expect(position.shares).to eq(0.0)
      expect(position.status).to eq("closed")
    end

    it "recalculates position correctly with remaining trades" do
      create(:trade, portfolio: portfolio, asset: asset, position: position,
             side: :buy, shares: 5.0, price_per_share: 160.0, total_amount: 800.0,
             executed_at: 3.days.ago)

      result = described_class.call(user: user, trade_id: trade.id)

      expect(result).to be_success
      position.reload
      expect(position.shares).to eq(5.0)
      expect(position.status).to eq("open")
    end
  end

  describe "30-day delete guard" do
    it "does not undo an old sale when it was bought again since" do
      portfolio.positions.destroy_all
      old = create(:position, portfolio: portfolio, asset: asset, shares: 0, avg_cost: 10, status: :closed, closed_at: 2.months.ago)
      newer = create(:position, portfolio: portfolio, asset: asset, shares: 5, avg_cost: 20)
      leg = ->(position, side, shares, at) { create(:trade, portfolio: portfolio, asset: asset, position: position, side: side, shares: shares, price_per_share: 10, executed_at: at) }
      leg.(old, :buy, 10, 4.months.ago)
      sale = leg.(old, :sell, 10, 3.months.ago)
      leg.(newer, :buy, 5, 1.month.ago)

      expect(described_class.call(user: user, trade_id: sale.id).failure.first).to eq(:bought_again)
      expect(sale.reload).not_to be_discarded
      expect(portfolio.positions.open.sole).to eq(newer)

      newer.trades.each { |trade| described_class.call(user: user, trade_id: trade.id) }
      expect(described_class.call(user: user, trade_id: sale.id)).to be_success
      expect(portfolio.positions.open.sole).to have_attributes(id: old.id, shares: 10)
    end

    it "still deletes an old trade that was saved today" do
      trade.update_column(:executed_at, 1.year.ago)

      expect(described_class.call(user: user, trade_id: trade.id)).to be_success
    end

    it "rejects deletion of trades older than 30 days" do
      trade.update_columns(executed_at: 31.days.ago, created_at: 31.days.ago)

      result = described_class.call(user: user, trade_id: trade.id)

      expect(result).to be_failure
      expect(result.failure).to eq([ :too_old, "Cannot delete trades older than 30 days" ])
    end
  end

  describe "authorization" do
    it "rejects deletion from non-owner" do
      other_user = create(:user, email: "other@test.com")
      create(:portfolio, user: other_user)

      result = described_class.call(user: other_user, trade_id: trade.id)

      expect(result).to be_failure
      expect(result.failure).to eq([ :unauthorized, "Not authorized to delete this trade" ])
    end
  end

  describe "idempotency" do
    it "rejects deletion of already discarded trade" do
      trade.discard!

      result = described_class.call(user: user, trade_id: trade.id)

      expect(result).to be_failure
      expect(result.failure).to eq([ :already_discarded, "Trade already deleted" ])
    end
  end

  describe "event publishing" do
    it "publishes TradeDeleted event" do
      handler = class_double(Trading::Handlers::LogTradeDelete, call: nil).as_stubbed_const
      EventBus.subscribe(Trading::Events::TradeDeleted, handler)

      result = described_class.call(user: user, trade_id: trade.id)

      expect(result).to be_success
      expect(handler).to have_received(:call).with(an_instance_of(Trading::Events::TradeDeleted))
    end
  end

  describe "not found" do
    it "fails when trade does not exist" do
      result = described_class.call(user: user, trade_id: 999999)

      expect(result).to be_failure
      expect(result.failure).to eq([ :not_found, "Trade not found" ])
    end
  end

  # F2.2: the sale after it needs these shares, so the delete is refused whole.
  describe "a buy a later sale depends on" do
    let!(:sale) do
      create(:trade, portfolio: portfolio, asset: asset, position: position, side: :sell, shares: 8.0,
                     price_per_share: 160.0, total_amount: 1280.0, executed_at: 4.days.ago)
    end

    it "is refused, and leaves the trade and the position as they were" do
      position.resync_from_trades!

      result = described_class.call(user: user, trade_id: trade.id)

      expect(result.failure.first).to eq(:leaves_negative)
      expect(trade.reload).not_to be_discarded
      expect(position.reload.shares).to eq(2.0)
    end

    it "is refused even when a buy after the sale would cover the total" do
      create(:trade, portfolio: portfolio, asset: asset, position: position, side: :buy, shares: 10.0,
                     price_per_share: 170.0, total_amount: 1700.0, executed_at: 3.days.ago)
      position.resync_from_trades!

      expect(described_class.call(user: user, trade_id: trade.id).failure.first).to eq(:leaves_negative)
      expect(trade.reload).not_to be_discarded
    end
  end
end
