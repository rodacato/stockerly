module Trading
  module UseCases
    # Trades recorded before there was a rate for their day keep it empty; this fills what is known now.
    class FillMissingRates < SimpleUseCase
      def call
        filled, skipped = Trade.kept.where(fx_rate_at_execution: nil).find_each.partition { |trade| fill(trade) }
        rebuild_history(filled)
        { filled: filled, skipped: skipped }
      end

      private

      def rebuild_history(trades)
        trades.group_by(&:portfolio).each { |portfolio, filled| RebuildSnapshots.call(portfolio: portfolio, from: filled.map(&:executed_at).min.to_date) }
      end

      def fill(trade)
        rate = Domain::ExecutionRate.capture(currency: trade.currency, at_date: trade.executed_at.to_date)
        rate && trade.update!(fx_rate_at_execution: rate)
      end
    end
  end
end
