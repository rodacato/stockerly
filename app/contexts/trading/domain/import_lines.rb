module Trading
  module Domain
    # The rows of a file as the owner reads them before saving. One that looks like a trade
    # he has, or that he deleted before, says so: only he knows if it goes in.
    class ImportLines
      Line = Data.define(:asset, :side, :shares, :price, :currency, :on, :note) do
        def repeated? = note == :repeated
      end

      def self.call(portfolio:, rows:, assets:, file_ids:)
        saved = portfolio.trades.kept.where(asset: assets.values).order(:executed_at, :id).reject { |trade| file_ids.include?(TradeIdentity.of(trade)) }
        deleted = portfolio.trades.discarded.where(external_id: rows.pluck(:external_id).compact_blank).pluck(:external_id).to_set

        rows.map do |row|
          asset = assets.fetch(row[:asset_symbol].upcase)
          trade = { side: row[:side], on: Time.zone.parse(row[:executed_at]).to_date, shares: row[:shares], price: row[:price_per_share] }
          repeated = TradeLikeness.take(saved, asset_id: asset.id, **trade)
          note = if repeated then :repeated elsif deleted.include?(row[:external_id]) then :deleted end
          Line.new(asset: asset, currency: row[:currency], note: note, **trade)
        end
      end
    end
  end
end
