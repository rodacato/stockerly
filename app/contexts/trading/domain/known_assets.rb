module Trading
  module Domain
    # symbol => asset for the symbols a file names, retired tickers included.
    class KnownAssets
      def self.by_symbol(symbols)
        found = Asset.where(symbol: symbols).index_by(&:symbol)
        found.merge(by_former_symbol(symbols - found.keys))
      end

      # Only what no live ticker claimed: retired symbols get reassigned, so a live SATS
      # must win over an ECHO that used to be called that.
      def self.by_former_symbol(unclaimed)
        return {} if unclaimed.empty?

        Asset.where("former_symbols && ARRAY[?]::varchar[]", unclaimed).each_with_object({}) do |asset, found|
          asset.former_symbols.each { |former| found[former] = asset if unclaimed.include?(former) }
        end
      end
      private_class_method :by_former_symbol
    end
  end
end
