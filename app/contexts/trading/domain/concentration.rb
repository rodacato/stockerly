module Trading
  module Domain
    # What share of the money sits in each sector. What a fund holds inside is not
    # known, so it is a part of its own and never counted as "not technology".
    class Concentration
      Part = Data.define(:kind, :name, :percent)
      KINDS = { "etf" => :funds, "index" => :funds, "crypto" => :crypto, "fixed_income" => :fixed_income }.freeze

      def self.call(portfolio:, assets:, currency:)
        sectors = MarketData::Queries::AssetSectors.call(assets: assets)
        shares = portfolio.allocation_by_sector(currency: currency, sector_of: ->(asset) { key_for(asset, sectors) })
        total = shares.values.sum
        return [] unless total.positive?

        shares.map { |(kind, name), amount| Part.new(kind: kind, name: name, percent: amount / total * 100) }.sort_by { |part| -part.percent }
      end

      def self.key_for(asset, sectors)
        kind = KINDS[asset.asset_type]
        return [ kind, nil ] if kind

        sectors[asset.id] ? [ :sector, sectors[asset.id] ] : [ :unclassified, nil ]
      end
      private_class_method :key_for
    end
  end
end
