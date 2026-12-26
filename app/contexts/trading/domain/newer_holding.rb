module Trading
  module Domain
    # Undoing an old sale reopens a closed position; what was bought since is the same
    # holding, not a second one.
    class NewerHolding
      def initialize(position)
        @position = position
        @newer = position.portfolio.positions.open.where(asset_id: position.asset_id, maturity_date: position.maturity_date).where.not(id: position.id).first
      end

      # One typed in without its trades cannot be re-derived, so it stays apart.
      def join!
        return unless @newer && @newer.shares == @newer.shares_from_trades

        @newer.trades.find_each { |trade| trade.update!(position: @position) }
        @newer.reload.destroy!
        @position.trades.reset
        @position.assign_attributes(labels: labels, notes: notes)
      end

      private

      def pair = [ @position, @newer ]
      def labels = pair.flat_map(&:labels).compact.uniq
      def notes = pair.map(&:notes).compact_blank.join("\n").presence
    end
  end
end
