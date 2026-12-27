module Trading
  module UseCases
    class UpdateTrade < ApplicationUseCase
      MAX_EDIT_AGE_DAYS = Trade::MODIFICATION_WINDOW.in_days.to_i
      # fx_rate_at_execution is stored at this scale; a capture is compared at it.
      FX_RATE_SCALE = 8

      def call(user:, params:)
        attrs = yield validate(Trading::Contracts::UpdateTradeContract, params)
        attrs = blanks_as_unchanged(attrs)

        trade = Trade.find(attrs[:trade_id])
        attrs = across_splits(trade, attrs)
        portfolio = user.portfolio
        return Failure([ :not_found, "Portfolio not found" ]) unless portfolio
        return Failure([ :unauthorized, "Not authorized to edit this trade" ]) unless trade.portfolio_id == portfolio.id
        return Failure([ :too_old, "Cannot edit trades older than #{MAX_EDIT_AGE_DAYS} days" ]) if trade.past_modification_window?

        previous_values = extract_previous(trade, attrs)
        refusal = update_and_resync(trade, attrs)
        return Failure([ refusal, "Other trades depend on this one" ]) if refusal

        publish(Events::TradeUpdated.new(
          trade_id: trade.id,
          user_id: user.id,
          position_id: trade.position_id || 0,
          changes: previous_values
        ))

        Success(trade)
      end

      private

      # Same rule as DeleteTrade: an edit that would leave a later sale without
      # its shares is undone whole.
      def update_and_resync(trade, attrs)
        refusal = nil
        Trade.transaction do
          update_trade(trade, attrs)
          if position_affecting_change?(attrs)
            position = trade.position
            refusal = position&.refusal
            raise ActiveRecord::Rollback if refusal

            position&.resync_from_trades!
          end
        end
        trade.reload if refusal
        refusal
      end

      # The edit row posts every field; an emptied date means unchanged and an
      # emptied fee means no fee, never a NULL the column refuses.
      def blanks_as_unchanged(attrs)
        attrs = attrs.except(:executed_at) if attrs[:executed_at].blank?
        attrs = attrs.merge(fee: 0) if attrs.key?(:fee) && attrs[:fee].nil?
        attrs
      end

      # Its figures were converted for the old day; moved past a split and otherwise left alone, they are converted for the new one.
      def across_splits(trade, attrs)
        return attrs unless attrs.key?(:executed_at) && %i[shares price_per_share].all? { |field| unchanged?(trade, attrs, field) }

        was, now = [ trade.executed_at, parse_executed_at(attrs[:executed_at]) ].map { |at| Trading::Domain::SplitsSince.new(trade.asset, at.to_date) }
        return attrs if was.ratio == now.ratio

        attrs.merge(shares: now.shares(trade.shares / was.ratio), price_per_share: now.price(trade.price_per_share * was.ratio))
      end

      def unchanged?(trade, attrs, field)
        stored = trade.public_send(field)
        !attrs.key?(field) || (attrs[field].to_d - stored).abs < Position::SHARE_RESIDUE
      end

      def extract_previous(trade, attrs)
        changes = {}
        changes[:shares] = trade.shares.to_f if attrs.key?(:shares)
        changes[:price_per_share] = trade.price_per_share.to_f if attrs.key?(:price_per_share)
        changes[:fee] = trade.fee.to_f if attrs.key?(:fee)
        changes[:executed_at] = trade.executed_at.iso8601 if attrs.key?(:executed_at)
        changes
      end

      def update_trade(trade, attrs)
        updatable = attrs.slice(:shares, :price_per_share, :fee)
        if attrs.key?(:executed_at)
          updatable[:executed_at] = parse_executed_at(attrs[:executed_at])
          updatable[:fx_rate_at_execution] = recaptured_rate(trade, updatable[:executed_at])
        end
        updatable[:total_amount] = (updatable[:shares] || trade.shares) * (updatable[:price_per_share] || trade.price_per_share)
        trade.update!(updatable)
      end

      # The rate belongs to the day the trade executed. One that differs from
      # what the old day would have captured was typed by hand, and stays.
      def recaptured_rate(trade, executed_at)
        captured = ->(at) { Trading::Domain::ExecutionRate.capture(currency: trade.currency, at_date: at.to_date) }
        stored = trade.fx_rate_at_execution
        return stored unless stored.nil? || stored == captured.call(trade.executed_at)&.round(FX_RATE_SCALE)

        captured.call(executed_at)
      end

      def position_affecting_change?(attrs)
        attrs.key?(:shares) || attrs.key?(:price_per_share) || attrs.key?(:executed_at)
      end

      def parse_executed_at(value)
        Time.zone.parse(value)
      rescue ArgumentError
        Time.current
      end
    end
  end
end
