module Trading
  module Domain
    # The rows of a file as the owner reads them before saving. A row with no id of
    # its own that equals a saved trade is marked: only he knows if it is the same one.
    class ImportLines
      Line = Data.define(:asset, :side, :shares, :price, :currency, :on, :repeated)

      def self.call(portfolio:, rows:, assets:)
        saved = portfolio.trades.kept.where(asset: assets.values).to_set { |trade| key(trade.asset_id, trade.side, trade.executed_at, trade.shares * trade.price_per_share) }

        rows.map do |row|
          asset = assets.fetch(row[:asset_symbol].upcase)
          at = Time.zone.parse(row[:executed_at])
          same = row[:external_id].blank? && saved.include?(key(asset.id, row[:side], at, row[:shares] * row[:price_per_share]))
          Line.new(asset: asset, side: row[:side], shares: row[:shares], price: row[:price_per_share], currency: row[:currency], on: at.to_date, repeated: same)
        end
      end

      def self.key(asset_id, side, at, amount) = [ asset_id, side, at.to_date, amount.round(2) ]
      private_class_method :key
    end
  end
end
