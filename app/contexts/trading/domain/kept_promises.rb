module Trading
  module Domain
    # The purchases and sales he said he would make that the trades of a file show done. Closing a
    # sale stops watching its exits, so it is closed only when nothing is in doubt: he sold what he
    # said, and bought none of it since. Otherwise it stays open for him to close, and so does a
    # purchase of the same asset, whose exit could not start beside the old ones.
    # `saved` are the lines sure to go in: one that may be a trade he has counts once he says it is not.
    class KeptPromises
      WITHIN = 10
      ENOUGH_BOUGHT = BigDecimal("0.5")
      ENOUGH_SOLD = BigDecimal("0.9")

      attr_reader :all

      def initialize(portfolio, lines, saved: lines)
        @portfolio = portfolio
        @lines = lines
        @saved = saved
        @agreed_sales = portfolio.decisions.answers.latest_per_asset.includes(:asset).select(&:agreed_sale?)
        @all = bought + @agreed_sales.select { |decision| sold?(decision) }
      end

      private

      def bought
        left = @saved.select { |line| line.side == "buy" }
        @portfolio.decisions.open_purchases.includes(:asset).order(:id).where.not(asset: @agreed_sales.map(&:asset)).select do |decision|
          enough_for(decision, left)&.each { |line| left.delete_at(left.index(line)) }
        end
      end

      def enough_for(decision, left)
        spent = 0
        candidates = near(left, decision)
        count = candidates.index { |line| (spent += paid_in(decision.asset.currency, line)) >= decision.amount * ENOUGH_BOUGHT }
        candidates.first(count + 1) if count
      end

      # Without that day's rate it counts for nothing, and the plan stays open for him to close.
      def paid_in(currency, line)
        line.shares * line.price * (FxRateHistory.rate_on(base: line.currency, quote: currency, date: line.on) || 0)
      end

      def sold?(decision)
        sells = near(@lines, decision).select { |line| line.side == "sell" }
        return false if sells.empty? || in_doubt?(decision.asset) || bought_since?(decision)

        sold = sells.sum(&:shares) + sold_before(decision)
        kept = held_after(decision.asset)
        return kept <= Position::SHARE_RESIDUE if decision.part == "all"

        sold >= (kept + sold) * Decision::PARTS.fetch(decision.part) * ENOUGH_SOLD
      end

      def in_doubt?(asset) = @lines.any? { |line| line.asset == asset && line.doubtful? }

      def bought_since?(decision)
        day = LocalDay.of(decision.created_at)
        plans = @portfolio.decisions.buy.where(asset: decision.asset)

        @lines.any? { |line| line.asset == decision.asset && line.side == "buy" && line.on >= day } ||
          @portfolio.trades.kept.buys.exists?(asset: decision.asset, executed_at: day.beginning_of_day.., created_at: decision.created_at..) ||
          plans.merge(Decision.open_purchases).or(plans.where(settled_at: decision.created_at..)).exists?
      end

      # In an earlier file. What was already recorded when he decided is not part of the promise.
      def sold_before(decision)
        @portfolio.trades.kept.sells.where(asset: decision.asset, executed_at: LocalDay.of(decision.created_at).beginning_of_day.., created_at: decision.created_at..).sum(:shares)
      end

      def held_after(asset)
        @portfolio.open_positions.where(asset: asset).sum(:shares) +
          @lines.select { |line| line.asset == asset }.sum { |line| line.side == "buy" ? line.shares : -line.shares }
      end

      def near(lines, decision)
        day = LocalDay.of(decision.created_at)
        lines.select { |line| line.asset == decision.asset && line.on.between?(day, day + WITHIN) }
      end
    end
  end
end
