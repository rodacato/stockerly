module Trading
  module UseCases
    class LoadToday < SimpleUseCase
      Row = Data.define(:asset, :gain, :fall, :exits, :last, :current) do
        def agreed_sale = (last if last&.agreed_sale?)
        def sold = (last if last&.sold_all?)
        def to_answer = agreed_sale ? [] : exits.select(&:pending?)
        def pending? = agreed_sale.present? || to_answer.any?
      end

      def call(user:)
        portfolio = user.portfolio
        rows = portfolio ? rows_for(portfolio) : []
        purchases = portfolio ? portfolio.decisions.open_purchases.includes(:asset).newest_first.to_a : []

        savings = Domain::SavingsAgenda.new(portfolio) if portfolio
        questions = savings&.questions || []

        {
          market: MarketData::Queries::MarketFall.call,
          outcome: outcome_of(portfolio, rows),
          pending: rows.flat_map(&:to_answer).sort_by(&:crossed_at),
          sales: rows.filter_map(&:agreed_sale),
          purchases: purchases,
          reviews: portfolio ? portfolio.decisions.due_for_review.includes(:asset).order(:created_at).to_a : [],
          unsure: rows.reject(&:current),
          questions: questions,
          state: questions.any? ? :pending : state_of(portfolio, rows, purchases, savings),
          upcoming: (Queries::HoldingEvents.call(user: user) + (savings&.upcoming || [])).sort_by { |event| event[:date] },
          landed: savings&.landed || [],
          rows: rows,
          watched: watched(user, rows)
        }
      end

      private

      # Calm needs fresh prices: an exit nobody can check is "I do not know" and
      # never "nothing to do" (ADR-033). An old price nothing watches is only named.
      def state_of(portfolio, rows, purchases, savings)
        return :pending if purchases.any? || rows.any?(&:pending?)
        return :savings if rows.empty? && savings&.any?
        return portfolio&.trades&.kept&.exists? ? :sold_out : :empty if rows.empty?

        return :first_prices if rows.all? { |row| never_priced?(row.asset) }

        blind = rows.reject(&:current)
        blind.any? { |row| row.exits.any? } || blind.size == rows.size ? :unsure : :calm
      end

      # On its way, which is not the same as old; a source that already failed is.
      def never_priced?(asset) = asset.active? && asset.price_updated_at.nil? && asset.last_sync_error.nil?

      def rows_for(portfolio)
        positions = portfolio.open_positions.includes(:asset).to_a
        falls = MarketData::Queries::FallsFromHigh.call(positions.map(&:asset))
        exits = portfolio.exit_prices.includes(:asset).order(:side).group_by(&:asset_id)
        written = portfolio.decisions.answers.latest_per_asset.includes(:asset).index_by(&:asset_id)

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

      def outcome_of(portfolio, rows)
        return nil if rows.empty?

        Domain::FxDegradation.new.figure do
          usd, mxn = %w[USD MXN].map { |currency| portfolio.total_unrealized_gain(currency: currency) }
          Domain::Outcome.for(portfolio, usd: usd, mxn: mxn)
        end
      end

      def watched(user, rows)
        user.watchlist_items.includes(:asset).map(&:asset).reject { |asset| rows.any? { |row| row.asset == asset } }.sort_by(&:symbol)
      end
    end
  end
end
