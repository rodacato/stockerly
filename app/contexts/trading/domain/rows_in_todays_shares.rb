module Trading
  module Domain
    # A file from a broker states each trade in the shares of its day, and one exported here names
    # the splits it carries. Each row takes the applied ones that came later, and names them. What it
    # printed goes along, because the cents its price was rounded to tell which trade it is.
    class RowsInTodaysShares
      def self.call(...) = new(...).rows

      def initialize(rows, assets)
        @rows = rows
        @assets = assets
        @splits = SplitAdjustment.where(asset_id: assets.values).order(:ex_date).group_by(&:asset_id)
      end

      def rows = @rows.map { |row| restated(row) }

      private

      def restated(row)
        named = AppliedSplits.parse(row[:splits_applied])
        since = [ Time.zone.parse(row[:executed_at]).to_date, *named.pluck(:ex_date) ].max
        later = @splits.fetch(@assets.fetch(row[:asset_symbol].upcase).id, []).select { |split| split.ex_date > since }
        row = row.merge(printed: printed(row, named)) if named.any?
        return row if later.empty?

        ratio = ratio_of(later.map { |split| split.slice(:ratio_from, :ratio_to).symbolize_keys })
        row.merge(shares: row[:shares] * ratio, price_per_share: row[:price_per_share] / ratio, printed: row[:printed] || row.values_at(:shares, :price_per_share),
                  splits_applied: [ row[:splits_applied].presence, AppliedSplits.dump(later) ].compact.join("; "))
      end

      def printed(row, named) = [ row[:shares] / ratio_of(named), row[:price_per_share] * ratio_of(named) ].map { |figure| figure.round(8) }

      def ratio_of(splits) = splits.reduce(1.to_d) { |product, split| product * split[:ratio_to] / split[:ratio_from] }
    end
  end
end
