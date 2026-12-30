# Adjusts positions and historical trades for a stock split.
# Trades are rewritten into post-split terms; positions are re-derived from them.
module Trading
  module Domain
    class SplitAdjuster
      def initialize(asset_id:, ex_date:, ratio_from:, ratio_to:)
        @asset_id = asset_id
        @ex_date = ex_date.to_date
        @ratio_from = ratio_from
        @ratio_to = ratio_to
        @ratio = ratio_to.to_d / ratio_from
      end

      # The adjustment is recorded first: its unique index is what makes a
      # Mission Control retry a no-op, and it rolls back with the rewrites.
      def adjust!
        SplitAdjustment.transaction(requires_new: true) do
          record_adjustment!
          adjust_trades!
          adjust_positions!
          adjust_exit_prices!
          adjust_decisions!
          outdate_snapshots!
        end
      rescue ActiveRecord::RecordNotUnique
        nil
      end

      private

      def record_adjustment!
        SplitAdjustment.create!(
          asset_id: @asset_id, ex_date: @ex_date,
          ratio_from: @ratio_from, ratio_to: @ratio_to
        )
      end

      def adjust_trades!
        Trade.where(asset_id: @asset_id)
          .kept
          .where(executed_at: ...@ex_date)
          .find_each do |trade|
            trade.update!(
              shares: trade.shares * @ratio,
              price_per_share: trade.price_per_share / @ratio
            )
          end
      end

      # The row lock is what makes two splits landing at once compose instead of
      # overwriting each other: the second waits, then re-reads what the first left.
      def adjust_positions!
        Position.where(asset_id: @asset_id).find_each do |position|
          position.with_lock do
            rewrite(position)
            position.update!(ended_exits: position.ended_exits.map { |memory| rescaled(memory) })
          end
        end
      end

      def adjust_exit_prices!
        ExitPrice.where(asset_id: @asset_id, set_at: ...@ex_date).find_each { |exit_price| exit_price.rescale(@ratio, @ex_date).save! }
      end

      # A trade noted since the split was valued in the old shares at closes already in the new ones.
      def outdate_snapshots!
        Trade.kept.where(asset_id: @asset_id, executed_at: ...@ex_date, created_at: @ex_date.beginning_of_day..)
             .group(:portfolio_id).minimum(:executed_at).each { |id, first| Portfolio.find(id).outdate_snapshots(from: first.to_date) }
      end

      # Exits that are not live yet, or could be given back: those of a purchase and of a sale made.
      def adjust_decisions!
        written = Decision.where(asset_id: @asset_id, created_at: ...@ex_date)
        written.buy.find_each do |purchase|
          rescale_confirmed_exit(purchase)
          purchase.update!(price: purchase.price&./(@ratio), exit_price: purchase.exit_price&./(@ratio))
        end
        Decision.where(asset_id: @asset_id).sell.settled.find_each { |sale| sale.update!(released_exits: sale.released_exits.map { |memory| rescaled(memory) }) }
      end

      # Confirmed after the ex-date but before the split was known: it was written in the old shares.
      def rescale_confirmed_exit(purchase)
        ExitPrice.where(asset_id: @asset_id, portfolio_id: purchase.portfolio_id, side: purchase.exit_side, set_at: purchase.settled_at)
                 .where(set_at: @ex_date..).find_each { |exit_price| exit_price.rescale(@ratio, @ex_date).save! }
      end

      def rescaled(memory)
        exit_price = ExitPrice.new(memory)
        exit_price.set_at < @ex_date ? exit_price.rescale(@ratio, @ex_date).slice(*ExitPrice::MEMORY) : memory
      end

      # A split neither buys nor sells, so the position's lifecycle is not its
      # business — only the numbers the rewritten trades now imply.
      def rewrite(position)
        return scale(position) if position.trades.kept.empty?

        position.recalculate_avg_cost!
        position.update!(shares: position.shares_from_trades)
      end

      # Shares entered without a trade history have nothing to re-derive from, so
      # they are scaled — but only when they were held before the split happened.
      def scale(position)
        return unless position.opened_at&.to_date&.< @ex_date

        position.update!(
          shares: position.shares * @ratio,
          avg_cost: position.avg_cost / @ratio
        )
      end
    end
  end
end
