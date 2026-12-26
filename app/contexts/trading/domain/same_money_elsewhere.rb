module Trading
  module Domain
    # The same pesos, put in and taken out on the same days, in three places: his
    # investments, the S&P 500 and CETES. A row without its data says so (ADR-023).
    class SameMoneyElsewhere
      PESOS = "MXN".freeze

      Row = Data.define(:place, :gain, :missing_on, :ran_out) do
        def initialize(place:, gain: nil, missing_on: nil, ran_out: false) = super
      end

      def self.call(portfolio:)
        first_day = portfolio.trades.kept.minimum(:executed_at)&.to_date
        return [] unless first_day

        worth = portfolio.total_value(currency: PESOS)
        flows = ExternalFlows.new(portfolio, currency: PESOS).by_date(first_day..Date.current)
        put_in = flows.values.sum

        [ Row.new(place: portfolio.trades.kept.sells.exists? ? :mine_with_sales : :mine, gain: worth - put_in), index_row(portfolio, worth, put_in), cetes_row(flows, put_in) ].compact
      end

      def self.index_row(portfolio, worth, put_in)
        same = SameCashComparison.call(portfolio: portfolio, currency: PESOS, market_value: worth)
        return nil unless same

        same.available? ? Row.new(place: :index, gain: same.benchmark - put_in) : Row.new(place: :index, missing_on: same.missing_on, ran_out: same.ran_out)
      end

      def self.cetes_row(flows, put_in)
        growth = MarketData::Queries::CetesReinvestedReturn.growth_from(flows.keys)
        missing_on = growth.keys.sort.find { |date| growth[date].nil? }
        return Row.new(place: :cetes, missing_on: missing_on) if missing_on

        worth = flows.sum { |date, amount| amount * growth[date] }
        worth.negative? ? Row.new(place: :cetes, ran_out: true) : Row.new(place: :cetes, gain: worth - put_in)
      end
      private_class_method :index_row, :cetes_row
    end
  end
end
