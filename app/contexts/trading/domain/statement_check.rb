module Trading
  module Domain
    # Where the shares a statement says he held at its close differ from what would be recorded
    # once its trades are in. It only points: which side is wrong is for him to say.
    class StatementCheck
      Difference = Data.define(:symbol, :asset, :stated, :recorded) do
        def missing = stated - recorded
      end

      def initialize(portfolio, holdings:, on:, ids:)
        @portfolio = portfolio
        @on = on
        @ids = ids
        @assets = KnownAssets.by_symbol(holdings.keys)
        @holdings = holdings
      end

      # `lines` are the trades about to be saved, already in today's shares. One that may be a trade
      # he has counts once, as the statement states it, and one he deleted stays deleted.
      def differences(lines)
        recorded = recorded_shares(lines)
        stated = @holdings.map { |symbol, shares| [ symbol, @assets[symbol], shares ] }
        gone = (recorded.keys & (from_statements(lines) - @assets.values)).map { |asset| [ asset.symbol, asset, 0.to_d ] }

        (stated + gone).filter_map do |symbol, asset, shares|
          difference = Difference.new(symbol: symbol, asset: asset, stated: in_todays_shares(asset, shares), recorded: recorded.fetch(asset, 0.to_d))
          difference if difference.missing.abs > tolerance(asset)
        end.sort_by(&:symbol)
      end

      private

      def recorded_shares(lines)
        moves = (trades - lines.filter_map(&:standing_match)).map { |trade| [ trade.asset, trade.side, trade.shares ] } +
                lines.select { |line| line.on <= @on && line.note != :deleted }.map { |line| [ line.asset, line.side, line.shares ] }
        moves.each_with_object(Hash.new(0.to_d)) { |(asset, side, shares), held| held[asset] += side == "buy" ? shares : -shares }
             .reject { |_, shares| shares.abs <= Position::SHARE_RESIDUE }
      end

      # One typed on the last evening may be dated the next day, and is still of this month.
      def trades
        @trades ||= @portfolio.trades.kept.includes(:asset).where(executed_at: ...(@on + 2).beginning_of_day).select do |trade|
          trade.executed_at <= @on.end_of_day || @ids.include?(TradeIdentity.of(trade))
        end
      end

      # What this broker never mentioned may be held at another one.
      def from_statements(lines)
        (trades.select { |trade| trade.external_id&.start_with?(StatementIds::PREFIX) || @ids.include?(TradeIdentity.of(trade)) } + lines).map(&:asset).uniq
      end

      def in_todays_shares(asset, shares)
        splits_of(asset).reduce(shares) { |held, split| held * split.ratio_to / split.ratio_from }
      end

      def splits_of(asset) = asset ? SplitAdjustment.where(asset: asset, ex_date: @on.next_day..) : []

      # A broker prints nine decimals; a split multiplies what they round away.
      def tolerance(asset) = in_todays_shares(asset, BigDecimal("0.000001"))
    end
  end
end
