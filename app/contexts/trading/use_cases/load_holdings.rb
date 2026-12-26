module Trading
  module UseCases
    # Compras: how the purchases have done, and what they lean on.
    class LoadHoldings < SimpleUseCase
      LATEST = 20

      Buy = Data.define(:trade, :percent)

      def call(user:, all_buys: false)
        portfolio = user.portfolio
        positions = portfolio ? portfolio.open_positions.includes(:asset).to_a : []
        last_trade = portfolio&.trades&.kept&.maximum(:executed_at)
        return { empty: true } unless last_trade || positions.any?

        fx = Domain::FxDegradation.new
        buys = portfolio.trades.kept.buys.order(executed_at: :desc, id: :desc)

        {
          empty: false,
          sold_out: positions.empty?,
          last_trade_on: last_trade&.to_date,
          totals: (fx.figure { totals(portfolio) } if positions.any?),
          unpriced: positions.map(&:asset).select { |asset| asset.current_price.nil? },
          stale: positions.map(&:asset).reject { |asset| asset.current_price.nil? || Domain::QuoteFreshness.current?(asset) },
          elsewhere: Domain::FxDegradation.new.figure([]) { Domain::SameMoneyElsewhere.call(portfolio: portfolio) },
          concentration: Domain::FxDegradation.new.figure([]) { Domain::Concentration.call(portfolio: portfolio, assets: positions.map(&:asset), currency: "USD") },
          buys: buys.limit(all_buys ? nil : LATEST).includes(:asset).map { |trade| Buy.new(trade: trade, percent: since(trade)) },
          buys_count: buys.count
        }
      end

      private

      def totals(portfolio)
        usd, mxn = %w[USD MXN].map { |currency| portfolio.total_unrealized_gain(currency: currency) }
        worth, pesos = %w[USD MXN].map { |currency| portfolio.total_value(currency: currency) }
        cost = worth - usd
        { worth: worth, cost: cost, dollar: ({ paid: (pesos - mxn) / cost, today: pesos / worth } if cost.positive? && worth.positive?),
          outcome: Domain::Outcome.for(portfolio, usd: usd, mxn: mxn) }
      end

      # In the asset's own currency: how the purchase did, without the dollar's part.
      def since(trade)
        now = trade.asset.current_price
        (now - trade.price_per_share) / trade.price_per_share * 100 if now && trade.currency == trade.asset.currency
      end
    end
  end
end
