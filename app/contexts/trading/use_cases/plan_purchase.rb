module Trading
  module UseCases
    # One purchase, split among one or several assets, before going to the broker.
    # Its exits are kept with it and only start once it is confirmed as made.
    class PlanPurchase < ApplicationUseCase
      Line = Data.define(:asset, :amount, :exit_price, :exit_side)

      # `lines` is symbol => { amount:, exit_price: }, as typed, with the prices the form showed.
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
        results = assets.index_with { |asset| Contracts::PurchaseLineContract.new.call(line_params(lines[asset.symbol], asset)) }
        errors = plan.errors.to_h.merge(results.reject { |_, line| line.success? }.to_h { |asset, line| [ asset.symbol, line.errors.to_h ] })
        return Failure([ :validation, errors ]) if errors.any?

        Success([ plan.to_h, results.map { |asset, line| line_from(asset, line) } ])
      end

      def line_params(typed, asset)
        line = strip(typed)
        line.merge(current_price: Domain::SeenPrice.parse(line, asset))
      end

      def line_from(asset, line)
        exit_price = Domain::TypedPrice.parse(line[:exit_price])
        side = exit_price && (exit_price < line[:current_price] ? "below" : "above")
        Line.new(asset: asset, amount: Domain::TypedPrice.parse(line[:amount], scale: 2), exit_price: exit_price, exit_side: side)
      end

      def strip(typed) = typed.to_h.symbolize_keys.transform_values { |text| text.to_s.strip }

      def purchase_key(form_key, attrs, split)
        Digest::UUID.uuid_v5(Digest::UUID::OID_NAMESPACE, [ form_key.presence || SecureRandom.uuid, attrs, split.map { |line| [ line.asset.id, line.amount, line.exit_price ] } ].to_json)
      end

      def save(portfolio, attrs, split, key)
        portfolio.with_lock { split.map { |line| saved_line(portfolio, attrs, line, key) } }
      end

      # The same form sent again finds what it saved, and saves anew only what he cancelled since.
      def saved_line(portfolio, attrs, line, key)
        saved = portfolio.decisions.find_by(purchase_key: key, asset: line.asset)
        return create_line(portfolio, attrs, line, key) unless saved
        return saved unless Decision.buy_dropped.exists?(replaces_id: saved.id)

        saved_line(portfolio, attrs, line, Digest::UUID.uuid_v5(key, saved.id.to_s))
      end

      def create_line(portfolio, attrs, line, key)
        portfolio.decisions.create!(asset: line.asset, kind: :buy, reason: attrs[:reason], exit_note: attrs[:exit_note].presence, amount: line.amount,
                                    exit_side: line.exit_side, exit_price: line.exit_price, price: line.asset.current_price, purchase_key: key)
      end
    end
  end
end
