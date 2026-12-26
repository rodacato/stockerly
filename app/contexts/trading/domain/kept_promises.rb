module Trading
  module Domain
    # The purchases and sales he said he would make that the trades of a file show done. A sale
    # that falls short stays open: closing it would stop watching what he still holds.
    class KeptPromises
      WITHIN = 10
      ENOUGH_BOUGHT = BigDecimal("0.5")
      ENOUGH_SOLD = BigDecimal("0.9")

      attr_reader :purchases, :sales

      def initialize(portfolio, lines)
        @portfolio = portfolio
        @lines = lines
        @purchases = bought(portfolio.decisions.open_purchases.includes(:asset).order(:id))
        @sales = portfolio.decisions.answers.latest_per_asset.includes(:asset).select { |decision| decision.agreed_sale? && sold?(decision) }
      end

      def all = purchases + sales

      private

      def bought(decisions)
        left = @lines.select { |line| line.side == "buy" }
        decisions.select do |decision|
          taken = enough_for(decision, left)
          taken&.each { |line| left.delete_at(left.index(line)) }
        end
      end

      def enough_for(decision, left)
        spent = 0
        near(left, decision).each.with_index(1) do |line, count|
          spent += line.shares * line.price
          return near(left, decision).first(count) if spent >= decision.amount * ENOUGH_BOUGHT
        end
        nil
      end

      def sold?(decision)
        mine = @lines.select { |line| line.asset == decision.asset }
        sold = near(mine, decision).select { |line| line.side == "sell" }.sum(&:shares)
        kept = held(decision.asset) + mine.sum { |line| line.side == "buy" ? line.shares : -line.shares }
        return sold.positive? && kept <= Position::SHARE_RESIDUE if decision.part == "all"

        sold.positive? && sold >= (kept + sold) * Decision::PARTS.fetch(decision.part) * ENOUGH_SOLD
      end

      def held(asset) = @portfolio.open_positions.where(asset: asset).sum(:shares)

      def near(lines, decision)
        day = LocalDay.of(decision.created_at)
        lines.select { |line| line.asset == decision.asset && line.on.between?(day, day + WITHIN) }
      end
    end
  end
end
