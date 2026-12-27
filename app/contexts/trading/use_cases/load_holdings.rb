module Trading
  module UseCases
    # Compras: how the purchases have done, what they lean on, and every trade behind them.
    class LoadHoldings < SimpleUseCase
      LATEST = 20

      Sold = Data.define(:asset, :on, :gain)

      def call(user:, all_trades: false)
        portfolio = user.portfolio
        positions = portfolio ? portfolio.open_positions.includes(:asset).to_a : []
        last_trade = portfolio&.trades&.kept&.maximum(:executed_at)
        followed = followed(user, positions)
        return { empty: true, followed: followed } unless last_trade || positions.any?

        fx = Domain::FxDegradation.new
        trades = portfolio.trades.kept.order(executed_at: :desc, id: :desc)
        currency = user.preferred_currency

        {
          empty: false,
          sold_out: positions.empty?,
          last_trade_on: last_trade&.to_date,
          totals: (fx.figure { totals(portfolio) } if positions.any?),
          unpriced: positions.map(&:asset).select { |asset| asset.current_price.nil? },
          stale: positions.map(&:asset).reject { |asset| asset.current_price.nil? || Domain::QuoteFreshness.current?(asset) },
          held: Domain::HeldNow.call(portfolio: portfolio, positions: positions),
          elsewhere: Domain::FxDegradation.new.figure([]) { Domain::SameMoneyElsewhere.call(portfolio: portfolio) },
          concentration: Domain::FxDegradation.new.figure([]) { Domain::Concentration.call(portfolio: portfolio, assets: positions.map(&:asset), currency: "USD") },
          dollars: Domain::FxDegradation.new.figure { Domain::CurrencyExposure.call(by_currency: portfolio.allocation_by_currency(currency: "MXN")) },
          currency: currency,
          over_time: Domain::FxDegradation.new.figure([]) { Domain::WorthOverTime.call(portfolio: portfolio, currency: currency) },
          trades: trades.limit(all_trades ? nil : LATEST).includes(:asset).to_a,
          trades_count: trades.count,
          sold: sold(portfolio, currency),
          dividends: portfolio.dividend_payments.recent.includes(dividend: :asset).to_a,
          followed: followed
        }
      end

      private

      def followed(user, positions)
        user.watchlist_items.where.not(asset_id: positions.map(&:asset_id)).includes(:asset).sort_by { |item| item.asset.symbol }
      end

      def totals(portfolio)
        usd, mxn = %w[USD MXN].map { |currency| portfolio.total_unrealized_gain(currency: currency) }
        worth, pesos = %w[USD MXN].map { |currency| portfolio.total_value(currency: currency) }
        cost = worth - usd
        { worth: worth, pesos: pesos, cost: cost, dollar: ({ paid: (pesos - mxn) / cost, today: pesos / worth } if cost.positive? && worth.positive?),
          outcome: Domain::Outcome.for(portfolio, usd: usd, mxn: mxn) }
      end

      def sold(portfolio, currency)
        closed = portfolio.closed_positions.includes(:asset, :trades).filter_map do |position|
          last = position.trades.select { |trade| trade.sell? && !trade.discarded? }.max_by(&:executed_at)
          Sold.new(asset: position.asset, on: last.executed_at.to_date, gain: Domain::FxDegradation.new.figure { Domain::RealizedGain.new(position, currency: currency).amount }) if last
        end
        closed.sort_by(&:on).reverse
      end
    end
  end
end
