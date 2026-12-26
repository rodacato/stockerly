module Trading
  module Domain
    # What buying this much of an asset would change. Each figure is nil when an
    # input is missing, never zero (ADR-023).
    class PurchaseEffect
      PESOS = "MXN".freeze

      Reading = Data.define(:pesos, :paid, :new_paid, :weight, :worst_fall, :at_worst)

      # `total` is what the whole purchase adds, in pesos: the other lines weigh too.
      def self.call(portfolio:, asset:, amount:, total:)
        position = portfolio.open_positions.find_by(asset: asset)
        shares = position&.shares.to_d
        paid = position&.avg_cost.to_d
        pesos = pesos(portfolio, asset, amount)
        fall = MarketData::Queries::WorstFall.call(asset)

        Reading.new(pesos: pesos, paid: position&.avg_cost, new_paid: ((shares * paid) + amount) / (shares + (amount / asset.current_price)),
                    weight: weight(portfolio, asset, shares, pesos, total), worst_fall: fall, at_worst: fall && (amount * fall / 100))
      end

      def self.pesos(portfolio, asset, amount)
        FxDegradation.new.figure { portfolio.convert(amount, from: asset.currency, to: PESOS) }
      end

      def self.weight(portfolio, asset, shares, pesos, total)
        return nil unless pesos && total

        FxDegradation.new.figure do
          held = portfolio.convert(shares * asset.current_price, from: asset.currency, to: PESOS)
          (held + pesos) / (portfolio.total_value(currency: PESOS) + total) * 100
        end
      end
      private_class_method :weight
    end
  end
end
