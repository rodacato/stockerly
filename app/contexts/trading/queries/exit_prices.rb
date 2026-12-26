module Trading
  module Queries
    # Public read API (ADR-025): the exit prices of what is held, as plain data.
    class ExitPrices
      def self.call(portfolio: Portfolio.first, asset_id: nil)
        return [] unless portfolio

        exits = portfolio.exit_prices.where(asset_id: portfolio.open_positions.select(:asset_id))
        exits = exits.where(asset_id: asset_id) if asset_id
        exits.includes(:asset).order(:asset_id, :side).map do |exit_price|
          { id: exit_price.id, asset_id: exit_price.asset_id, symbol: exit_price.asset.symbol,
            side: exit_price.side.to_sym, price: exit_price.price, currency: exit_price.asset.currency }
        end
      end
    end
  end
end
