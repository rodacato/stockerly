module Trading
  module Domain
    # What the lots with a known yearly rate pay together, beside how much prices rose. The
    # inflation-linked ones state their rate over it, so they are left apart.
    class SavingsAgainstInflation
      LINKED = %w[UDIBONO].freeze

      Reading = Data.define(:rate, :inflation, :month, :over) do
        def ahead? = rate > inflation
      end

      def self.call(lots, inflation: MarketData::Queries::AnnualInflation.call)
        linked, fixed = lots.partition { |lot| LINKED.include?(lot.issuer) }
        Reading.new(rate: average(fixed), inflation: inflation&.fetch(:rate), month: inflation&.fetch(:month), over: average(linked))
      end

      def self.average(lots)
        value = lots.sum(&:value)
        lots.sum { |lot| lot.rate * lot.value } / value if value.positive?
      end
      private_class_method :average
    end
  end
end
