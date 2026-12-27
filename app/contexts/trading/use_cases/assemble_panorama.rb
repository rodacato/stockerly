module Trading
  module UseCases
    # The Panorama (slice 3) — the daily cockpit that replaces /dashboard.
    # Four blocks: the patrimonio strip, the sentiment carousel, the
    # signals that carry a verb (ADR-013), and the radar.
    class AssemblePanorama < SimpleUseCase
      RADAR_LIMIT = 6
      SIGNALS_LIMIT = 3
      EARNINGS_WINDOW_DAYS = 7
      POLICY_WINDOW_DAYS = 7
      POLICY_CURRENCY = { "Fed" => "USD", "Banxico" => "MXN" }.freeze
      VS_CETES_PERIOD = 1.month

      SentimentCard = Data.define(:key, :value, :label_key, :delta, :as_of) do
        def initialize(key:, value:, label_key:, delta: nil, as_of: nil) = super
      end
      RadarEntry = Data.define(:kind, :record, :asset, :change, :maturity_days)

      def call(user:)
        portfolio = user.portfolio
        currency  = user.preferred_currency
        fx        = Domain::FxDegradation.new
        summary   = fx.figure { Trading::Domain::PortfolioSummary.prewarmed(portfolio, currency: currency) }
        positions = open_positions(portfolio)
        watched   = user.watchlist_items.includes(:asset).to_a
        closes    = MarketData::Queries::PriceSeries.recent_closes(asset_ids_of(positions, watched))
        day_changes = MarketData::Domain::DayChange.by_asset(closes)

        vs_cetes = positions.any? && currency == "MXN" ? vs_cetes(fx, portfolio, currency) : nil
        quotes_reliable = quotes_reliable?(fx, summary, positions, watched)
        plan_status = plan_status(fx, portfolio, currency)

        {
          currency: currency,
          summary: summary,
          fx_unavailable: portfolio.present? && fx.degraded?,
          prices_unavailable: fx.prices_unavailable?,
          vs_cetes: vs_cetes,
          plan_status: plan_status,
          stale_watched: stale_watched(positions, watched),
          headlines: headlines(positions, watched),
          today: today(user, positions, watched, quotes_reliable, plan_status),
          sentiment_cards: sentiment_cards(user),
          signals: signals(positions, watched),
          signals_window_days: MarketData::Queries::NotableObservations::WINDOW_DAYS,
          radar: radar(positions, watched, day_changes),
          tracks_anything: positions.any? || watched.any?,
          sparkline_closes: closes,
          day_changes: day_changes
        }
      end

      private

      # Valuing here is the load-bearing part: AssembleDashboard built the
      # summary lazily, so Portfolio#convert raised in the template instead.

      # The verdict stands on what is held: one abandoned watched asset must not
      # turn every day into "sin cotizaciones". Watched assets only vouch for
      # themselves (see `stale_watched`), unless they are all there is.
      def quotes_reliable?(fx, summary, positions, watched)
        return false if fx.degraded? || fx.prices_unavailable?
        return summary&.quotes_current? == true if positions.any?

        watched.any? { |item| Domain::QuoteFreshness.current?(item.asset) }
      end

      def stale_watched(positions, watched)
        held = positions.map(&:asset_id)

        watched.reject { |item| held.include?(item.asset_id) || Domain::QuoteFreshness.current?(item.asset) }
               .map { |item| item.asset.symbol }
      end

      def today(user, positions, watched, quotes_reliable, plan_status)
        Domain::TodayBrief.call(
          tracks_anything: positions.any? || watched.any?,
          quotes_reliable: quotes_reliable,
          candidates: maturity_items(positions) + earnings_items(positions) + policy_items(positions) + target_items(user, watched) +
                      plan_items(plan_status)
        )
      end

      # Net capital added this month is in MXN because the plan is: a missing
      # rate makes the contribution unknown (nil), never zero.
      def plan_status(fx, portfolio, currency)
        plan = portfolio&.plan
        return nil unless plan

        allocation = fx.figure({}) { portfolio.allocation_by_asset_type(currency: currency) }
        contributed = fx.figure do
          Domain::ExternalFlows.new(portfolio, currency: "MXN").between(Date.current.beginning_of_month, Date.current)
        end
        Domain::PlanStatus.call(plan: plan, allocation: allocation, contributed: contributed)
      end

      def headlines(positions, watched)
        MarketData::Queries::RecentNews.for_symbols(symbols: (positions + watched).map { |entry| entry.asset.symbol }).to_a
      end

      def plan_items(status)
        return [] unless status

        shares = status.off_shares.map do |share|
          Domain::TodayBrief::Item.new(kind: :allocation, subject: share.key, actual: share.actual,
                                       target: share.target, gap: share.gap)
        end
        return shares unless status.contribution_missing?

        shares + [ Domain::TodayBrief::Item.new(kind: :contribution, target: status.planned) ]
      end

      def maturity_items(positions)
        positions.filter_map do |position|
          days = Domain::MaturityWindow.days_until(position)
          next unless days

          Domain::TodayBrief::Item.new(kind: :maturity, asset: position.asset, days: days,
                                       date: position.maturity_date, gap: nil)
        end
      end

      # A central bank's decision is worth a look when something held is
      # quoted in that bank's currency.
      def policy_items(positions)
        currencies = positions.map { |position| position.asset.currency }.uniq

        MarketData::Queries::UpcomingPolicyDates.within(days: POLICY_WINDOW_DAYS)
                                                .select { |event| currencies.include?(POLICY_CURRENCY[event.source]) }
                                                .map do |event|
          Domain::TodayBrief::Item.new(kind: :macro, days: (event.date - Date.current).to_i, date: event.date,
                                       label: "#{event.source} · #{event.title}", tentative: event.tentative)
        end
      end

      # One item per report day: a season is a moment, not a row per company (D160).
      def earnings_items(positions)
        held = positions.map(&:asset_id)

        MarketData::Queries::UpcomingEarnings.within(days: EARNINGS_WINDOW_DAYS)
                                             .select { |event| held.include?(event.asset_id) }
                                             .group_by { |event| event.report_date.to_date }
                                             .map do |date, events|
          assets = events.map(&:asset).uniq.sort_by(&:symbol)
          Domain::TodayBrief::Item.new(kind: :earnings, asset: assets.first, assets: assets,
                                       days: (date - Date.current).to_i, date: date, gap: nil)
        end
      end

      def target_items(user, watched)
        gaps = Domain::WatchlistProximity.gaps(user)

        watched.filter_map do |item|
          gap = gaps[item.asset.symbol]
          next unless gap && gap <= Domain::TodayBrief::NEAR_TARGET_PERCENT
          next unless Domain::QuoteFreshness.current?(item.asset)

          Domain::TodayBrief::Item.new(kind: :target, asset: item.asset, days: nil, date: nil, gap: gap)
        end
      end

      # The same rule the Consolidado applies, over the last month: the
      # return that ignores deposits, against CETES rolled into new auctions.
      def vs_cetes(fx, portfolio, currency)
        from = [ VS_CETES_PERIOD.ago.to_date, portfolio.inception_date || Date.current ].max
        dates = portfolio.snapshots.current.where(date: from..Date.current).order(:date).pluck(:date)
        from = dates.first || from
        to = dates.last || Date.current
        twr = fx.figure { Domain::TimeWeightedReturn.new(portfolio, currency: currency).between(from: from, to: to) }
        return nil unless twr

        Domain::CetesComparison.between(twr, from, to)&.merge(as_of: to)
      end

      def open_positions(portfolio)
        return [] unless portfolio

        portfolio.open_positions.includes(:asset).to_a
      end

      def sentiment_cards(user)
        fear_greed = MarketData::Queries::CurrentFearGreed.call

        [
          fear_greed_card(:crypto, fear_greed[:crypto], fear_greed[:crypto_history]),
          volatility_card,
          watchlist_card(user)
        ].compact
      end

      def fear_greed_card(key, reading, history)
        return nil unless reading

        SentimentCard.new(
          key: key,
          value: reading.value,
          label_key: normalize(reading.classification),
          delta: previous_value(history)&.then { |prev| reading.value - prev }
        )
      end

      # The last reading from a different day than the current one. Anchoring on
      # the reading's own date rather than on Date.current matters after
      # midnight, when the freshest reading is already "yesterday" and the naive
      # filter compares it against itself.
      def previous_value(history)
        rows = history.to_a
        return nil if rows.empty?

        current_day = rows.last.first.to_date
        rows.reject { |fetched_at, _| fetched_at.to_date == current_day }.last&.last
      end

      def volatility_card
        reading = MarketData::Queries::CurrentVolatility.call
        return nil unless reading

        SentimentCard.new(key: :volatility, value: reading.value, label_key: reading.level, as_of: reading.as_of)
      end

      def watchlist_card(user)
        return nil if user.watchlist_items.empty?

        sentiment = MarketData::Domain::MarketSentiment.for_user(user)
        SentimentCard.new(
          key: :watchlist,
          value: sentiment[:value],
          label_key: normalize(sentiment[:label]),
          delta: MarketData::Domain::MarketSentiment.delta_for_user(user)
        )
      end

      def normalize(label) = label.to_s.parameterize(separator: "_")

      def signals(positions, watched)
        MarketData::Queries::NotableObservations.call(
          asset_ids: asset_ids_of(positions, watched),
          limit: SIGNALS_LIMIT
        )
      end

      def asset_ids_of(positions, watched)
        (positions.map(&:asset_id) + watched.map(&:asset_id)).uniq
      end

      # "Con actividad hoy" is taken literally: the asset moved, or a fixed
      # income position matures soon enough that its silence is the news.
      # ADR-021: an asset with no computable day change has not been quiet, it
      # is unknown — so it is not reported as activity either way.
      # A held asset that is also watched appears once, as the position.
      def radar(positions, watched, day_changes)
        held_ids = positions.map(&:asset_id)
        entries = positions.map { |p| entry_for(:position, p, Domain::MaturityWindow.days_until(p), day_changes) } +
                  watched.reject { |w| held_ids.include?(w.asset_id) }
                         .map { |w| entry_for(:watchlist, w, nil, day_changes) }

        entries
          .select { |e| e.change&.nonzero? || e.maturity_days }
          .sort_by { |e| [ e.maturity_days ? 0 : 1, -e.change.to_f.abs ] }
          .first(RADAR_LIMIT)
      end

      def entry_for(kind, record, maturity_days, day_changes)
        asset = record.asset
        RadarEntry.new(
          kind: kind,
          record: record,
          asset: asset,
          change: day_changes[asset.id],
          maturity_days: maturity_days
        )
      end
    end
  end
end
