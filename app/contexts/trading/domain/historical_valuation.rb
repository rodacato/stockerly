module Trading
  module Domain
    # What the portfolio was worth on a past date, derived from the trades
    # rather than read from a snapshot. Loads each collection once and answers
    # per-date from memory, because a rebuild asks about hundreds of days.
    class HistoricalValuation
      def initialize(portfolio, currency:, approximate: false)
        @portfolio = portfolio
        @currency  = currency
        @approximate = approximate
        @trades    = portfolio.trades.kept.includes(asset: :stock_splits).order(:executed_at).to_a
        @closes    = {}
      end

      def market_value_on(date)
        value_of_holdings_on(shares_on(date), date)
      end

      def value_of_holdings_on(holdings, date)
        holdings.sum { |asset, shares| value_of(asset, shares, date) }
      end

      # Shares held at the end of `date`. SplitAdjuster rewrites past trades
      # into post-split terms, so these are directly comparable to
      # Position#shares and to the closes below.
      def shares_on(date)
        cutoff = date.end_of_day
        held = Hash.new(0)

        @trades.each do |trade|
          break if trade.executed_at > cutoff

          held[trade.asset] += trade.side == "sell" ? -trade.shares : trade.shares
        end

        held.select { |_, shares| shares.positive? }
      end

      # One asset's value on a past date. `market_value_on` answers the same
      # question for the whole portfolio; the block that asks this one is per
      # position, and re-deriving it there would be a second calculation of a
      # sum this class already knows how to take.
      #
      # nil, not zero, when nothing was held: "you did not own this yet" and
      # "it was worth nothing" are different answers.
      def asset_value_on(asset, date)
        shares = shares_on(date)[asset]
        return nil if shares.nil? || shares.zero?
        return nil if close_on(asset, date).nil?

        value_of(asset, shares, date)
      end

      private

      def value_of(asset, shares, date)
        close = close_on(asset, date) || undated_price(asset)
        raise MissingPrice, "#{asset.symbol} on #{date}" if close.nil?

        @portfolio.convert(shares * close, from: asset.currency, to: @currency, at_date: date)
      end

      # CETES have no daily series. Today's price is close enough to value a day of
      # the whole portfolio, and wrong for comparing what they earned between two.
      def undated_price(asset) = (asset.current_price if @approximate && asset.asset_type_fixed_income?)

      # Markets close on weekends and holidays, so an exact-date lookup finds
      # nothing on a Saturday. Same rule FxRateHistory.rate_on already applies.
      def close_on(asset, date)
        later = history(asset).bsearch_index { |day, _| day > date } || history(asset).size
        history(asset)[later - 1].last if later.positive?
      end

      def history(asset)
        @closes[asset.id] ||= MarketData::Queries::PriceSeries.for(asset).closes_by_date.to_a
      end
    end
  end
end
