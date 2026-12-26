module Trading
  module UseCases
    class KeepHolding < ApplicationUseCase
      def call(portfolio:, asset:, params:, replaces: nil)
        refusal = Domain::DecisionGate.refusal(portfolio: portfolio, asset: asset)
        return Failure([ refusal, asset.symbol ]) if refusal

        attrs = yield validate(Contracts::KeepHoldingContract, typed(params).merge(current_price: asset.current_price))

        Success(save(portfolio, asset, attrs, replaces))
      end

      private

      def typed(params) = params.to_h.transform_values { |text| text.to_s.gsub("\r\n", "\n").strip }

      def save(portfolio, asset, attrs, replaces)
        price = Domain::TypedPrice.parse(attrs[:exit_price])
        side = price && (price < asset.current_price ? "below" : "above")

        portfolio.transaction do
          set_exit(portfolio, asset, side, price) if price
          portfolio.exit_prices.crossed.where(asset: asset).destroy_all
          portfolio.decisions.create!(asset: asset, kind: :keep, reason: attrs[:reason], replaces: replaces,
                                      exit_note: attrs[:exit_note].presence, exit_side: side, exit_price: price,
                                      price: asset.current_price)
        end
      end

      def set_exit(portfolio, asset, side, price)
        portfolio.exit_prices.find_or_initialize_by(asset: asset, side: side).move_to!(price)
      end
    end
  end
end
