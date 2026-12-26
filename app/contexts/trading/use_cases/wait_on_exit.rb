module Trading
  module UseCases
    # Puts a crossed exit off until a date, once per exit.
    class WaitOnExit < ApplicationUseCase
      def call(portfolio:, asset:, params:)
        refusal = Domain::DecisionGate.refusal(portfolio: portfolio, asset: asset)
        return Failure([ refusal, asset.symbol ]) if refusal

        pending = portfolio.exit_prices.where(asset: asset).select(&:pending?)
        return Failure([ :cannot_wait, asset.symbol ]) if pending.empty? || pending.any?(&:snoozed_until)

        attrs = yield validate(Contracts::WaitContract, params.to_h.transform_values { |text| text.to_s.strip })

        Success(save(portfolio, asset, pending, attrs))
      end

      private

      def save(portfolio, asset, pending, attrs)
        date = LocalDay.today + attrs[:days].to_i

        portfolio.transaction do
          pending.each { |exit_price| exit_price.update!(snoozed_until: date) }
          portfolio.decisions.create!(asset: asset, kind: :wait, reason: attrs[:reason], wait_until: date, price: asset.current_price)
        end
      end
    end
  end
end
