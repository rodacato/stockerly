module Trading
  module Handlers
    # Runs before the save answers, so no screen sets a trade beside a day that does not know it yet.
    class OutdateSnapshots
      def self.call(event)
        trade = Trade.find_by(id: event.trade_id)
        trade&.portfolio&.outdate_snapshots(from: RebuildSnapshotsOnBackdatedTrade.first_day(trade, event))
      end
    end
  end
end
