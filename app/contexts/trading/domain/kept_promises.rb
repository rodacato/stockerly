module Trading
  module Domain
    # The purchases and sales he said he would make that the trades of a file show done.
    class KeptPromises
      WITHIN = 10

      def self.in(portfolio, lines)
        open = portfolio.decisions.open_purchases.includes(:asset).order(:id).to_a +
               portfolio.decisions.answers.latest_per_asset.includes(:asset).select(&:agreed_sale?)
        left = lines.dup

        open.select do |decision|
          day = LocalDay.of(decision.created_at)
          index = left.index { |line| line.asset == decision.asset && line.side == decision.kind && line.on.between?(day, day + WITHIN) }
          left.delete_at(index) if index
        end
      end
    end
  end
end
