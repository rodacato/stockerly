module Trading
  module Domain
    # A file from a broker states each trade in the shares of its day. One that names the splits it
    # already carries is left as it is; the rest take the ones that came later, and name them.
    class RowsInTodaysShares
      def self.call(...) = new(...).rows

      def initialize(rows, assets)
        @rows = rows
        @assets = assets
        ids = assets.values.map(&:id)
        known = MarketData::Queries::KnownSplits.call(asset_ids: ids).map { |facts| SplitAdjustment.new(facts) }
        @splits = (SplitAdjustment.where(asset_id: ids).to_a + known).uniq { |split| [ split.asset_id, split.ex_date ] }
                    .select { |split| split.ex_date <= LocalDay.today }.sort_by(&:ex_date).group_by(&:asset_id)
      end

      def rows = @rows.map { |row| row[:splits_applied].present? ? row : restated(row) }

      private

      def restated(row)
        later = splits_after(row)
        return row if later.empty?

        ratio = later.reduce(1.to_d) { |product, split| product * split.ratio_to / split.ratio_from }
        row.merge(shares: row[:shares] * ratio, price_per_share: row[:price_per_share] / ratio, splits_applied: AppliedSplits.dump(later))
      end

      def splits_after(row)
        day = Time.zone.parse(row[:executed_at]).to_date
        @splits.fetch(@assets.fetch(row[:asset_symbol].upcase).id, []).select { |split| split.ex_date > day }
      end
    end
  end
end
