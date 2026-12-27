module Trading
  module UseCases
    # Recomputes portfolio_snapshots for a date range from the trades. Nothing
    # else ever rewrites a past snapshot, so without it a trade recorded late
    # would leave every day since describing a portfolio that did not include it.
    class RebuildSnapshots < SimpleUseCase
      def call(portfolio:, from:, to: Date.current, outdated_only: false)
        currency = portfolio.user.preferred_currency
        range = bounded_range(portfolio, from, to)
        return 0 if range.nil?

        portfolio.with_lock { rebuild(portfolio, currency, outdated_only ? portfolio.snapshots.where(outdated: true, date: range).pluck(:date) : range) }
      end

      private

      def rebuild(portfolio, currency, days)
        valuation = Domain::HistoricalValuation.new(portfolio, currency: currency, approximate: true)

        values = days.filter_map do |date|
          [ date, valuation.market_value_on(date) ]
        rescue Domain::MissingPrice, Domain::MissingFxRate
          # It stays outdated: an incomplete history cannot overwrite a recorded valuation with zero.
          nil
        end
        write(portfolio, currency, values)
      end

      # Never before the portfolio existed, never past today.
      def bounded_range(portfolio, from, to)
        first = [ from, portfolio.inception_date ].compact.max
        last  = [ to, Date.current ].min
        return nil if first > last

        first..last
      end

      # One statement for the whole range: a year of history was ~900 queries
      # (a find and an insert per day), which put the import's redirect past
      # the browser spec's wait. Idempotent by (portfolio_id, date), which
      # carries a unique index — a rebuild that raced the nightly job would
      # otherwise collide.
      def write(portfolio, currency, values)
        return 0 if values.empty?

        now = Time.current
        rows = values.map do |date, market_value|
          { portfolio_id: portfolio.id, date: date, currency: currency, total_value: market_value, outdated: false,
            created_at: now, updated_at: now }
        end
        PortfolioSnapshot.upsert_all(rows, unique_by: %i[portfolio_id date], update_only: %i[currency total_value outdated updated_at], record_timestamps: false) # rubocop:disable Rails/SkipsModelValidations -- rows are built from typed values above
        rows.size
      end
    end
  end
end
