module Trading
  module UseCases
    class KeepHolding < ApplicationUseCase
      # `answered` are the crossed exits the form showed: one crossed since then still waits for him.
      def call(portfolio:, asset:, params:, replaces: nil, seen_price: nil, answered: [])
        refusal = Domain::DecisionGate.refusal(portfolio: portfolio, asset: asset)
        return Failure([ refusal, asset.symbol ]) if refusal

        seen = Domain::SeenPrice.parse(seen_price, asset)
        attrs = yield validate(Contracts::KeepHoldingContract, typed(params).merge(current_price: seen))

        decision = save(portfolio, asset, attrs, replaces, seen, answered)
        WatchExitPrices.call(asset_id: asset.id, price: asset.current_price)
        Success(decision)
      end

      private

      def typed(params) = params.to_h.transform_values { |text| text.to_s.gsub("\r\n", "\n").strip }

      def save(portfolio, asset, attrs, replaces, seen, answered)
        price = Domain::TypedPrice.parse(attrs[:exit_price])
        side = price && (price < seen ? "below" : "above")

        portfolio.transaction do
          set_exit(portfolio, asset, side, price) if price
          portfolio.exit_prices.crossed.where(asset: asset, id: answered).destroy_all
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
