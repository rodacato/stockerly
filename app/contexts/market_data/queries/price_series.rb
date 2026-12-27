module MarketData
  module Queries
    # The single place daily price history is read from.
    #
    # ADR-016 stores one row per (asset, date, interval) today and keeps the
    # multi-source shape reachable — one row per (asset, date, interval,
    # source), which needs a resolution policy on every read. That policy has a
    # home only if the reads have one: scattered across the call sites, those
    # call sites *are* the migration.
    #
    # It is a read API in the ADR-002 sense: Trading may call it.
    class PriceSeries
      DAILY = "1d".freeze

      def self.for(asset, interval: DAILY) = new(asset, interval: interval)

      # The last `points` closes for many assets in ONE statement, oldest first.
      #
      # The obvious alternative — preloading :asset_price_histories — was built,
      # measured and reverted (X15): it loads the whole series to draw seven
      # points, and that cost grows with the table while a per-row query's does
      # not. Rails cannot limit a preloaded has_many, so the window function is
      # the only shape that beats both.
      def self.recent_closes(assets, points: 7, interval: DAILY)
        ids = Array(assets).map { |asset| asset.try(:id) || asset }.uniq
        return {} if ids.empty?

        ranked = AssetPriceHistory
                   .select("asset_id, close, date, ROW_NUMBER() OVER (PARTITION BY asset_id ORDER BY date DESC) AS rn")
                   .where(asset_id: ids, interval: interval)

        AssetPriceHistory.from(ranked, :asset_price_histories)
                         .where(rn: ..points)
                         .order(:asset_id, :date)
                         .pluck(:asset_id, :close)
                         .group_by(&:first)
                         .transform_values { |rows| rows.map(&:last) }
      end

      # Volumes from rows already in hand, minus today's. A running total would
      # drag the 5-day leg of a volume trend down by however early it is read.
      def self.closed_volumes(rows)
        rows.reject { |row| row.date >= Date.current }.map(&:volume)
      end

      # Same bargain for the fields ATR reads: today's high and low widen with
      # every sync, so a range taken before the close understates itself. A row
      # missing either is dropped rather than half-read.
      def self.closed_bars(rows)
        rows.reject { |row| row.date >= Date.current || row.high.nil? || row.low.nil? }
            .map { |row| { high: row.high.to_f, low: row.low.to_f, close: row.close.to_f } }
      end

      # Providers serve past prices already in today's shares, so only what was stored before a split needs its ratio.
      def self.in_todays_shares(splits, price, stored_at)
        price && splits.select { |split| stored_at.to_date < split.ex_date }.reduce(price) { |amount, split| amount * split.ratio_from / split.ratio_to }
      end

      def initialize(asset, interval: DAILY)
        @asset = asset
        @interval = interval
      end

      # Every row, oldest first.
      def all
        scope.order(:date)
      end

      def recent(days)
        since(days.days.ago.to_date)
      end

      def since(date)
        scope.where(date: date..).order(:date)
      end

      def between(from, to)
        scope.where(date: from..to).order(:date)
      end

      # The last `count` rows in chronological order. Uses the association when
      # it is already loaded, so an eager-loaded detail page does not re-query.
      # In today's shares, like closes_by_date and bars; the other reads give what is stored.
      def latest(count)
        rows = loaded? ? loaded_rows.last(count) : scope.order(date: :desc).limit(count).to_a.reverse
        restated(rows)
      end

      # The rows a chart draws, in the same shares as the indicators over them.
      def bars(from: nil) = restated((from ? since(from) : all).to_a)

      def closes_by_date
        rows = loaded? ? loaded_rows.map { |row| [ row.date, row.close, stored_at(row) ] } : scope.order(:date).pluck(:date, :close, Arel.sql("COALESCE(fetched_at, created_at)"))
        rows.to_h { |date, close, stored_at| [ date, self.class.in_todays_shares(splits, close, stored_at) ] }
      end

      # Bars whose day is over. Today's row is still accumulating — high, low
      # and volume grow with every sync — so anything reading those stops here.
      def closed
        scope.where(date: ...Date.current).order(:date)
      end

      def average_volume(days)
        closed.where(date: days.days.ago.to_date..).average(:volume).to_i
      end

      private

      attr_reader :asset, :interval

      def splits = asset.stock_splits.to_a

      def restated(rows) = splits.empty? ? rows : rows.map { |row| adjusted(row) }

      def stored_at(row) = row.fetched_at || row.created_at

      # A copy, so what is stored is never written back nor adjusted twice.
      def adjusted(row)
        ratio = self.class.in_todays_shares(splits, 1.to_d, stored_at(row))
        return row if ratio == 1

        row.dup.tap do |copy|
          copy.assign_attributes(%i[open high low close].index_with { |field| row[field]&.*(ratio) })
          copy.volume = row.volume / ratio if row.volume
          copy.readonly!
        end
      end

      def scope
        asset.asset_price_histories.where(interval: interval)
      end

      def loaded?
        interval == DAILY && asset.asset_price_histories.loaded?
      end

      def loaded_rows
        asset.asset_price_histories.select { |row| row.interval == interval }.sort_by(&:date)
      end
    end
  end
end
