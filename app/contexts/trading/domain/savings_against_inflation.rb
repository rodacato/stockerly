module Trading
  module Domain
    # What the lots with a plain yearly rate pay together, beside how much prices rose. The
    # inflation-linked ones state their rate over it, and any other may print only a spread.
    class SavingsAgainstInflation
      PLAIN = %w[CETES BONDDIA].freeze
      LINKED = %w[UDIBONO].freeze

      Reading = Data.define(:issuers, :rate, :inflation, :month, :over) do
        def ahead? = rate > inflation
      end

      def self.call(lots, inflation: MarketData::Queries::AnnualInflation.call)
        fixed, linked = [ PLAIN, LINKED ].map { |issuers| lots.select { |lot| issuers.include?(lot.issuer) } }
        Reading.new(issuers: fixed.map(&:issuer).uniq.sort.reverse, rate: average(fixed), inflation: inflation&.fetch(:rate), month: inflation&.fetch(:month), over: average(linked))
      end

      def self.average(lots)
        value = lots.sum(&:value)
        lots.sum { |lot| lot.rate * lot.value } / value if value.positive?
      end
      private_class_method :average
    end
  end
end
