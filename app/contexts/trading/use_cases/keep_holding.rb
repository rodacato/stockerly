module Trading
  module UseCases
    class KeepHolding < ApplicationUseCase
      def call(portfolio:, asset:, params:, replaces: nil)
        yield decidable(portfolio, asset)
        attrs = yield validate(Contracts::KeepHoldingContract, typed(params).merge(current_price: asset.current_price))

        Success(save(portfolio, asset, attrs, replaces))
      end

      private

      def typed(params) = params.to_h.transform_values { |text| text.to_s.strip }

      def decidable(portfolio, asset)
        return Failure([ :not_held, asset.symbol ]) unless portfolio.open_positions.exists?(asset: asset)
        return Failure([ :stale_price, asset.symbol ]) unless asset.current_price && Domain::QuoteFreshness.current?(asset)

        Success(asset)
      end

      def save(portfolio, asset, attrs, replaces)
        price = Domain::TypedPrice.parse(attrs[:exit_price])
        side = price && (price < asset.current_price ? "below" : "above")

        portfolio.transaction do
          set_exit(portfolio, asset, side, price) if price
          portfolio.decisions.create!(asset: asset, kind: :keep, reason: attrs[:reason], replaces: replaces,
                                      exit_note: attrs[:exit_note].presence, exit_side: side, exit_price: price,
                                      price: asset.current_price)
        end
      end

      def set_exit(portfolio, asset, side, price)
        portfolio.exit_prices.find_or_initialize_by(asset: asset, side: side).update!(price: price, set_at: Time.current)
      end
    end
  end
end
