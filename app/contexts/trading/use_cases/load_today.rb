module Trading
  module UseCases
    class LoadToday < SimpleUseCase
      Row = Data.define(:asset, :gain, :fall, :exits, :last, :current) do
        def agreed_sale = (last if last&.agreed_sale?)
        def to_answer = agreed_sale ? [] : exits.select(&:pending?)
        def pending? = agreed_sale.present? || to_answer.any?
      end

      def call(user:)
        portfolio = user.portfolio
        rows = portfolio ? rows_for(portfolio) : []

        {
          market: MarketData::Queries::MarketFall.call,
          result: result_of(portfolio, rows),
          pending: rows.flat_map(&:to_answer).sort_by(&:crossed_at),
          sales: rows.filter_map(&:agreed_sale),
          unsure: rows.reject(&:current),
          state: state_of(rows),
          upcoming: Queries::HoldingEvents.call(user: user),
          rows: rows,
          watched: watched(user, rows)
        }
      end

      private

      # Calm needs fresh prices: an exit nobody can check, or a market nobody
      # priced, is "I do not know" and never "nothing to do" (ADR-033).
      def state_of(rows)
        return :empty if rows.empty?
        return :pending if rows.any?(&:pending?)

        blind = rows.reject(&:current)
        blind.any? { |row| row.exits.any? } || blind.size == rows.size ? :unsure : :calm
      end

      def rows_for(portfolio)
        positions = portfolio.open_positions.includes(:asset).to_a
        falls = MarketData::Queries::FallsFromHigh.call(positions.map(&:asset))
        exits = portfolio.exit_prices.includes(:asset).order(:side).group_by(&:asset_id)

        written = portfolio.decisions.latest_per_asset.includes(:asset).index_by(&:asset_id)

        positions.map { |position| row_for(position, falls, exits, written) }.sort_by { |row| rank(row) }
      end

      def row_for(position, falls, exits, written)
        asset = position.asset
        Row.new(asset: asset, gain: position.total_gain, fall: falls[asset.id], exits: exits.fetch(asset.id, []), last: written[asset.id],
                current: asset.current_price.present? && Domain::QuoteFreshness.current?(asset))
      end

      def rank(row)
        [ row.pending? ? 0 : 1, row.exits.any? ? 0 : 1, -(row.fall&.percent || 0), row.asset.symbol ]
      end

      def result_of(portfolio, rows)
        return nil if rows.empty?

        Domain::FxDegradation.new.figure do
          Asset::SUPPORTED_CURRENCIES.index_with { |currency| portfolio.total_unrealized_gain(currency: currency) }
        end
      end

      def watched(user, rows)
        user.watchlist_items.includes(:asset).map(&:asset).reject { |asset| rows.any? { |row| row.asset == asset } }.sort_by(&:symbol)
      end
    end
  end
end
