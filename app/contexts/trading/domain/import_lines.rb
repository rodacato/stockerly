module Trading
  module Domain
    # The rows of a file as the owner reads them before saving. One that looks like a trade
    # he has, or that he deleted before, says so: only he knows if it goes in.
    class ImportLines
      Line = Data.define(:asset, :side, :shares, :price, :currency, :on, :note) do
        def repeated? = note == :repeated
      end

      def self.call(portfolio:, rows:, assets:, file_ids:)
        trades = portfolio.trades.where(asset: assets.values).order(:executed_at, :id).to_a
        deleted, saved = trades.partition(&:discarded?)
        saved = saved.reject { |trade| file_ids.include?(TradeIdentity.of(trade)) }
        named, deleted = deleted.partition { |trade| file_ids.include?(TradeIdentity.of(trade)) }
        named_ids = named.to_set { |trade| TradeIdentity.of(trade) }

        rows.map do |row|
          asset = assets.fetch(row[:asset_symbol].upcase)
          at = Time.zone.parse(row[:executed_at])
          trade = { side: row[:side], shares: row[:shares], price: row[:price_per_share] }
          look = { asset_id: asset.id, at: at, **trade }
          note = if TradeLikeness.take(saved, **look) then :repeated
          elsif named_ids.include?(row[:external_id]) || TradeLikeness.take(deleted, **look) then :deleted
          end
          Line.new(asset: asset, on: at.to_date, currency: row[:currency], note: note, **trade)
        end
      end
    end
  end
end
