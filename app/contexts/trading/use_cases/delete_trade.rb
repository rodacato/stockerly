module Trading
  module UseCases
    class DeleteTrade < ApplicationUseCase
      MAX_DELETE_AGE_DAYS = Trade::MODIFICATION_WINDOW.in_days.to_i

      def call(user:, trade_id:)
        trade = Trade.find_by(id: trade_id)
        return Failure([ :not_found, "Trade not found" ]) unless trade

        portfolio = user.portfolio
        return Failure([ :not_found, "Portfolio not found" ]) unless portfolio
        return Failure([ :unauthorized, "Not authorized to delete this trade" ]) unless trade.portfolio_id == portfolio.id
        return Failure([ :already_discarded, "Trade already deleted" ]) if trade.discarded?
        return Failure([ :too_old, "Cannot delete trades older than #{MAX_DELETE_AGE_DAYS} days" ]) if trade.past_modification_window?

        return Failure([ :leaves_negative, "A later sale needs these shares" ]) unless discard_and_resync(trade)

        publish(Events::TradeDeleted.new(
          trade_id: trade.id,
          user_id: user.id,
          position_id: trade.position_id || 0
        ))

        Success(trade)
      end

      private

      # A later sale may need the shares this buy brought in; the delete is
      # undone whole rather than leaving a discarded trade and a stale position.
      def discard_and_resync(trade)
        committed = Trade.transaction do
          trade.discard!
          position = trade.position
          raise ActiveRecord::Rollback if position&.oversold?

          position&.resync_from_trades!
          true
        end
        trade.reload unless committed
        committed
      end
    end
  end
end
