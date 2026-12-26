module Trading
  module Domain
    # What the same amount became since a decision, in the asset and in the S&P 500.
    # It states both and grades neither. Either figure missing leaves out the two (ADR-023).
    class DecisionResult
      INDEX = SameCashComparison::SYMBOL
      EACH = 100

      Reading = Data.define(:amount, :currency, :price_then, :price_now, :asset_worth, :index_worth, :missing) do
        def initialize(amount: nil, currency: nil, price_then: nil, price_now: nil, asset_worth: nil, index_worth: nil, missing: nil) = super
      end

      def self.call(decision) = new(decision).call

      def initialize(decision)
        @decision = decision
        @asset = decision.asset
        @day = LocalDay.of(decision.created_at)
      end

      def call
        asset_growth = growth_of_asset
        return Reading.new(missing: :asset) unless asset_growth

        index_growth = FxDegradation.new.figure { growth_of_index }
        return Reading.new(missing: :index) unless index_growth

        amount = @decision.amount || EACH
        Reading.new(amount: amount, currency: @asset.currency, price_then: price_in_todays_shares, price_now: @asset.current_price,
                    asset_worth: amount * asset_growth, index_worth: amount * index_growth)
      end

      private

      def growth_of_asset
        return nil unless @decision.price&.positive? && @asset.current_price && QuoteFreshness.current?(@asset)

        @asset.current_price / price_in_todays_shares
      end

      # A purchase is rewritten when the split arrives; the rest of the journal keeps what it said.
      def price_in_todays_shares
        return @decision.price if @decision.buy?

        SplitAdjustment.where(asset: @asset, ex_date: @day.next_day..).reduce(@decision.price) { |price, split| price * split.ratio_from / split.ratio_to }
      end

      def growth_of_index
        today = LocalDay.today
        closes = MarketData::Queries::ClosesOnDates.call(symbol: INDEX, dates: [ @day, today ])
        return nil unless closes[@day] && closes[today]

        closes[today] / closes[@day] * dollar_growth
      end

      def dollar_growth
        return 1 if @asset.currency == SameCashComparison::QUOTED_IN

        rates = [ nil, @day ].map { |date| @decision.portfolio.convert(1, from: SameCashComparison::QUOTED_IN, to: @asset.currency, at_date: date) }
        rates.first / rates.last
      end
    end
  end
end
