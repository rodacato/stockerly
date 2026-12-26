module MarketData
  module Queries
    # A year of daily closes, oldest first, in today's shares. Providers serve them
    # already adjusted, so only what was stored before a split needs its ratio.
    class YearCloses
      WINDOW = 1.year

      def self.split_assets(assets, today:) = StockSplit.where(asset: assets, ex_date: (today - WINDOW)..today).distinct.pluck(:asset_id).to_set

      def self.call(asset, today: Date.current)
        window = (today - WINDOW)..today
        splits = asset.stock_splits.where(ex_date: window).to_a

        PriceSeries.for(asset).between(window.begin, window.end).pluck(:close, Arel.sql("COALESCE(fetched_at, created_at)")).map do |close, stored_at|
          splits.select { |split| stored_at.to_date < split.ex_date }.reduce(close) { |price, split| price * split.ratio_from / split.ratio_to }
        end
      end
    end
  end
end
