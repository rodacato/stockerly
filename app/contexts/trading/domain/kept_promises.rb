module Trading
  module Domain
    # The purchases and sales he said he would make that the trades of a file show done. A sale
    # that falls short stays open: closing it would stop watching what he still holds.
    class KeptPromises
      WITHIN = 10
      ENOUGH_BOUGHT = BigDecimal("0.5")
      ENOUGH_SOLD = BigDecimal("0.9")

      Move = Data.define(:on, :side, :shares) do
        def signed = side == "buy" ? shares : -shares
      end

      def initialize(portfolio, lines)
        @portfolio = portfolio
        @lines = lines
        @bought_on = {}
        purchases = bought(portfolio.decisions.open_purchases.includes(:asset).order(:id))
        sales = portfolio.decisions.answers.latest_per_asset.includes(:asset).select { |decision| decision.agreed_sale? && sold?(decision) }
        @all = (purchases + sales).sort_by { |decision| [ done_on(decision), decision.kind ] }
      end

      # In the order the trades happened: a sale ends the exits of what was bought before it.
      attr_reader :all

      private

      def bought(decisions)
        left = @lines.select { |line| line.side == "buy" }
        decisions.select do |decision|
          taken = enough_for(decision, left)
          @bought_on[decision] = taken.last.on if taken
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

      def done_on(decision) = @bought_on[decision] || near(@lines, decision).select { |line| line.side == "sell" }.map(&:on).max

      # What he sold in an earlier file counts, and what he bought back afterwards does not.
      def sold?(decision)
        return false if near(@lines, decision).none? { |line| line.side == "sell" }

        day = LocalDay.of(decision.created_at)
        saved = saved_since(decision, day)
        moves = moves_since(decision.asset, day, saved)
        holding = shares_on(decision.asset, day, saved)
        window = moves.select { |move| move.on <= day + WITHIN }
        window = window[..(window.rindex { |move| move.side == "sell" })]
        return emptied?(holding, window) if decision.part == "all"

        bought, sold = %w[buy sell].map { |side| window.select { |move| move.side == side }.sum(&:shares) }
        sold >= (holding + bought) * Decision::PARTS.fetch(decision.part) * ENOUGH_SOLD
      end

      def emptied?(holding, moves)
        moves.any? do |move|
          holding += move.signed
          move.side == "sell" && holding <= Position::SHARE_RESIDUE
        end
      end

      def moves_since(asset, day, saved)
        lines = @lines.select { |line| line.asset == asset && line.on >= day }.map { |line| Move.new(on: line.on, side: line.side, shares: line.shares) }
        (saved + lines).sort_by { |move| [ move.on, move.side ] }
      end

      # What was already recorded when he decided is not part of what he agreed to.
      def saved_since(decision, day)
        @portfolio.trades.kept.where(asset: decision.asset, executed_at: day.beginning_of_day.., created_at: decision.created_at..).map { |trade| Move.new(on: trade.executed_at.to_date, side: trade.side, shares: trade.shares) }
      end

      def shares_on(asset, day, saved)
        before = @lines.select { |line| line.asset == asset && line.on < day }.sum { |line| line.side == "buy" ? line.shares : -line.shares }
        @portfolio.open_positions.where(asset: asset).sum(:shares) - saved.sum(&:signed) + before
      end

      def near(lines, decision)
        day = LocalDay.of(decision.created_at)
        lines.select { |line| line.asset == decision.asset && line.on.between?(day, day + WITHIN) }
      end
    end
  end
end
