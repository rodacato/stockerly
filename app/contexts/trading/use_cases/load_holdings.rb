module Trading
  module UseCases
    # Compras: how the purchases have done, and what they lean on.
    class LoadHoldings < SimpleUseCase
      LATEST = 20

      Buy = Data.define(:trade, :percent)

      def call(user:, all_buys: false)
        portfolio = user.portfolio
        positions = portfolio ? portfolio.open_positions.includes(:asset).to_a : []
        return { empty: true } if positions.empty?

        fx = Domain::FxDegradation.new
        buys = portfolio.trades.kept.buys.order(executed_at: :desc, id: :desc)

        {
          empty: false,
          totals: fx.figure { totals(portfolio) },
          prices_missing: fx.prices_unavailable?,
          stale: positions.reject { |position| Domain::QuoteFreshness.current?(position.asset) }.map(&:asset),
          elsewhere: Domain::FxDegradation.new.figure([]) { Domain::SameMoneyElsewhere.call(portfolio: portfolio) },
          concentration: Domain::FxDegradation.new.figure([]) { Domain::Concentration.call(portfolio: portfolio, assets: positions.map(&:asset), currency: "USD") },
          buys: buys.limit(all_buys ? nil : LATEST).includes(:asset).map { |trade| Buy.new(trade: trade, percent: since(trade)) },
          buys_count: buys.count
        }
      end

      private

      def totals(portfolio)
        usd, mxn = %w[USD MXN].map { |currency| portfolio.total_unrealized_gain(currency: currency) }
        worth = portfolio.total_value(currency: "USD")
        { worth: worth, cost: worth - usd, outcome: Domain::Outcome.for(portfolio, usd: usd, mxn: mxn) }
      end

      # In the asset's own currency: how the purchase did, without the dollar's part.
      def since(trade)
        now = trade.asset.current_price
        (now - trade.price_per_share) / trade.price_per_share * 100 if now && trade.currency == trade.asset.currency
      end
    end
  end
end
