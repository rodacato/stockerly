module Trading
  module Domain
    # The splits already applied here that came after a day, and what they make of its figures.
    class SplitsSince
      def initialize(asset, on)
        @splits = asset ? SplitAdjustment.where(asset: asset, ex_date: on.next_day..).order(:ex_date).to_a : []
      end

      attr_reader :splits

      delegate :any?, to: :splits

      def shares(amount) = amount.to_d * ratio

      def price(amount) = amount.to_d / ratio

      def ratio = @ratio ||= splits.reduce(1.to_d) { |product, split| product * split.ratio_to / split.ratio_from }
    end
  end
end
