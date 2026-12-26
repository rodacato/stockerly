module Trading
  module UseCases
    # One purchase, split among one or several assets, before going to the broker.
    # Its exits are kept with it and only start once it is confirmed as made.
    class PlanPurchase < ApplicationUseCase
      Line = Data.define(:asset, :amount, :exit_price)

      # `lines` is symbol => { amount:, exit_price: }, as typed.
      # `form_key` names one form: sending the same thing twice from it saves it once.
      def call(portfolio:, lines:, params:, form_key: nil, dry_run: false)
        assets = yield priced(lines.keys)
        attrs, split = yield checked(params, lines, assets)
        return Success(split) if dry_run

        Success(save(portfolio, attrs, split, purchase_key(form_key, attrs, split)))
      end

      private

      def priced(symbols)
        assets = Asset.where(symbol: symbols).where.not(asset_type: :fixed_income).order(:symbol).to_a
        return Failure([ :nothing_chosen, nil ]) if assets.empty? || assets.size < symbols.size

        stale = assets.find { |asset| !asset.current_price&.positive? || !Domain::QuoteFreshness.current?(asset) }
        stale ? Failure([ :stale_price, stale.symbol ]) : Success(assets)
      end

      # Every mistake at once: the form has one field per asset.
      def checked(params, lines, assets)
        plan = Contracts::PurchaseContract.new.call(strip(params))
        results = assets.index_with { |asset| Contracts::PurchaseLineContract.new.call(strip(lines[asset.symbol]).merge(current_price: asset.current_price)) }
        errors = plan.errors.to_h.merge(results.reject { |_, line| line.success? }.to_h { |asset, line| [ asset.symbol, line.errors.to_h ] })
        return Failure([ :validation, errors ]) if errors.any?

        Success([ plan.to_h, results.map { |asset, line| line_from(asset, line) } ])
      end

      def line_from(asset, line)
        Line.new(asset: asset, amount: Domain::TypedPrice.parse(line[:amount], scale: 2), exit_price: Domain::TypedPrice.parse(line[:exit_price]))
      end

      def strip(typed) = typed.to_h.symbolize_keys.transform_values { |text| text.to_s.strip }

      def purchase_key(form_key, attrs, split)
        Digest::UUID.uuid_v5(Digest::UUID::OID_NAMESPACE, [ form_key.presence || SecureRandom.uuid, attrs, split.map { |line| [ line.asset.id, line.amount, line.exit_price ] } ].to_json)
      end

      # Sent again: only what he cancelled since is saved anew, under a key that follows from it.
      def save_dropped(portfolio, attrs, split, key)
        saved = portfolio.decisions.where(purchase_key: key).to_a
        dropped = Decision.buy_dropped.where(replaces_id: saved).pluck(:replaces_id).sort
        again = saved.select { |decision| dropped.include?(decision.id) }.map(&:asset_id)
        return saved if again.empty?

        save(portfolio, attrs, split.select { |line| again.include?(line.asset.id) }, Digest::UUID.uuid_v5(key, dropped.join(",")))
      end

      def save(portfolio, attrs, split, key)
        portfolio.transaction do
          split.map do |line|
            price = line.asset.current_price
            side = line.exit_price && (line.exit_price < price ? "below" : "above")
            portfolio.decisions.create!(asset: line.asset, kind: :buy, reason: attrs[:reason], exit_note: attrs[:exit_note].presence, amount: line.amount,
                                        exit_side: side, exit_price: line.exit_price, price: price, purchase_key: key)
          end
        end
      rescue ActiveRecord::RecordNotUnique
        save_dropped(portfolio, attrs, split, key)
      end
    end
  end
end
