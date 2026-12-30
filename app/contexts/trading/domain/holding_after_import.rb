module Trading
  module Domain
    # What a holding ends up as with everything he chose from a file, corrections and new trades
    # together: one of them alone can look like a sale without its shares when the whole is right.
    class HoldingAfterImport
      attr_reader :asset, :position, :rows

      # `rows` are the trades to add and `corrected` the pairs of [ row, line ] written over his.
      def self.all(portfolio:, assets:, rows:, corrected: [])
        added = rows.group_by { |row| assets.fetch(row[:asset_symbol].upcase) }
        fixes = corrected.group_by { |_, line| line.asset }
        (added.keys + fixes.keys).uniq.flat_map { |asset| of(portfolio, asset, added.fetch(asset, []), fixes.fetch(asset, [])) }
      end

      def self.of(portfolio, asset, rows, fixes)
        pairs = fixes.group_by { |_, line| line.match.position_id }
        fixed = portfolio.positions.where(id: pairs.keys).order(:id).map { |position| new(asset, position, [], pairs.fetch(position.id)) }
        open = portfolio.positions.find_by(asset: asset, status: :open)
        # One he had sold out takes the new trades only when its correction leaves shares over or missing.
        host = fixed.find { |holding| open ? holding.position == open : !holding.even? }
        return fixed if rows.empty?

        (fixed - [ host ]) << new(asset, host&.position || open, rows, host&.pairs || [])
      end
      private_class_method :of

      attr_reader :pairs

      def initialize(asset, position, rows, pairs)
        @asset = asset
        @position = position
        @rows = rows
        @pairs = pairs
        @moved = rows.sum(0.to_d) { |row| change(row[:side], row[:shares]) } + pairs.sum(0.to_d) { |row, line| change(row[:side], row[:shares] - line.match.shares) }
      end

      def impossible?
        return Position.oversold?(legs.map { |at, *rest| [ at, 0, *rest ] }) unless position

        remaining.negative? || leaves_a_sale_short? || beside_another?
      end

      def even? = remaining.zero?

      # After its trades are written.
      def settle!(position)
        left = remaining(position)
        position.recalculate_avg_cost!
        return position.update!(shares: left, status: :open, closed_at: nil) unless left.zero?

        position.update!(shares: left, status: :closed, closed_at: (position.closed_at if position.closed?) || Time.current)
      end

      private

      def remaining(from = position)
        left = (from&.shares || 0) + @moved
        left.abs <= Position::SHARE_RESIDUE ? 0.to_d : left
      end

      def change(side, shares) = side == "buy" ? shares : -shares

      def legs = rows.map { |row| [ Time.zone.parse(row[:executed_at]), row[:side], row[:shares] ] }

      # A history that was already short is not this file's doing, unless it sells more.
      def leaves_a_sale_short?
        return false unless position.oversold?(legs, corrected: pairs.to_h { |row, line| [ line.match.id, row[:shares] ] })

        rows.any? { |row| row[:side] == "sell" } || !position.oversold?
      end

      def beside_another?
        position.closed? && !even? && position.portfolio.positions.open.exists?(asset: asset)
      end
    end
  end
end
