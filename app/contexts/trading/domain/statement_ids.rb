module Trading
  module Domain
    # A statement carries no order id. A trade already saved from another file or by
    # hand lends its own, so it is skipped; the rest get one that repeats every time.
    class StatementIds
      PREFIX = "bitso-statement:".freeze

      def initialize(portfolio, trades, assets)
        @assets = assets
        own = trades.index_with { |trade| "#{PREFIX}#{trade.on.iso8601}:#{trade.symbol}:#{trade.number}" }
        read_before, others = saved_in(portfolio, trades).partition { |saved| own.value?(saved.external_id) }
        known = read_before.to_set(&:external_id)

        @ids = own.to_h { |trade, id| [ trade, (borrowed(trade, others) unless known.include?(id)) || id ] }
      end

      def of(trade) = @ids.fetch(trade)

      def include?(id) = @ids.value?(id)

      private

      def saved_in(portfolio, trades)
        first, last = trades.map(&:on).minmax
        portfolio.trades.kept.where(asset: @assets.values, executed_at: first.beginning_of_day...(last + 2).beginning_of_day).order(:executed_at, :id).to_a
      end

      def borrowed(trade, others)
        asset = @assets[trade.symbol]
        same = asset && TradeLikeness.take(others, asset_id: asset.id, side: trade.side, at: trade.on.in_time_zone, shares: trade.shares, price: trade.price, amount: trade.amount)
        TradeIdentity.of(same) if same
      end
    end
  end
end
