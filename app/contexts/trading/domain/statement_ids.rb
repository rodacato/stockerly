module Trading
  module Domain
    # A statement carries no order id. A trade already saved from another file or by
    # hand lends its own, so it is skipped; the rest get one that repeats every time.
    class StatementIds
      def initialize(portfolio, trades, assets)
        @assets = assets
        own = trades.index_with { |trade| "bitso-statement:#{trade.on.iso8601}:#{trade.symbol}:#{trade.number}" }
        read_before, others = saved_in(portfolio, trades).partition { |saved| own.value?(saved.external_id) }
        known = read_before.to_set(&:external_id)

        @ids = own.to_h { |trade, id| [ trade, (borrowed(trade, others) unless known.include?(id)) || id ] }
      end

      def of(trade) = @ids.fetch(trade)

      private

      def saved_in(portfolio, trades)
        first, last = trades.map(&:on).minmax
        portfolio.trades.kept.where(asset: @assets.values, executed_at: first.beginning_of_day...(last + 2).beginning_of_day).order(:executed_at, :id).to_a
      end

      # Each saved trade answers for one line only: two equal purchases in a day are two.
      def borrowed(trade, others)
        index = others.index { |other| same?(trade, other) }
        TradeIdentity.of(others.delete_at(index)) if index
      end

      # By amount, which a split leaves as it was; shares and price it rewrites.
      def same?(trade, other)
        other.asset_id == @assets[trade.symbol]&.id && other.side == trade.side &&
          [ other.executed_at.to_date, LocalDay.of(other.executed_at) ].include?(trade.on) &&
          ((other.shares * other.price_per_share) - trade.amount).abs <= BitsoStatement::CENT * 2
      end
    end
  end
end
