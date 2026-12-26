module Trading
  module UseCases
    # What is open is read from live exits and the latest decision on each asset,
    # so nothing can say it is watched when it is not. The journal is everything.
    class LoadDecisions < SimpleUseCase
      JOURNAL = 50

      Item = Data.define(:asset, :state, :exit_price, :decision)

      def call(user:)
        portfolio = user.portfolio
        return { open: [], journal: [] } unless portfolio

        { open: open_items(portfolio), journal: portfolio.decisions.includes(:asset).newest_first.limit(JOURNAL).to_a }
      end

      private

      def open_items(portfolio)
        held = portfolio.open_positions.includes(:asset).map(&:asset).uniq
        latest = portfolio.decisions.latest_per_asset.includes(:asset).index_by(&:asset_id)
        exits = portfolio.exit_prices.where(asset: held).includes(:asset).order(:side).group_by(&:asset)

        items = agreed(latest.values, held) + held.flat_map { |asset| watched(exits.fetch(asset, []), latest[asset.id]) } + in_words(portfolio, held, latest) + unowned(portfolio, held)
        items.sort_by { |item| [ %i[to_sell to_buy to_answer].include?(item.state) ? 0 : 1, item.asset.symbol ] }
      end

      def agreed(decisions, held)
        decisions.filter_map do |decision|
          next Item.new(asset: decision.asset, state: :to_buy, exit_price: nil, decision: decision) if decision.agreed_purchase?

          Item.new(asset: decision.asset, state: :to_sell, exit_price: nil, decision: decision) if decision.agreed_sale? && held.include?(decision.asset)
        end
      end

      def watched(exits, decision)
        exits.map { |exit_price| Item.new(asset: exit_price.asset, state: state_of(exit_price, decision), exit_price: exit_price, decision: nil) }
      end

      def state_of(exit_price, decision)
        return :answered if exit_price.pending? && decision&.agreed_sale?
        return :to_answer if exit_price.pending?
        return :snoozed if exit_price.snoozed?

        Domain::QuoteFreshness.current?(exit_price.asset) ? :watching : :paused
      end

      # An exit on something not held yet starts when its purchase is uploaded.
      def unowned(portfolio, held)
        portfolio.decisions.latest_per_asset.includes(:asset).select { |decision| decision.settled_purchase? && held.exclude?(decision.asset) }
                 .filter_map do |decision|
          exit_price = portfolio.exit_prices.find_by(asset: decision.asset, set_at: decision.settled_at)
          Item.new(asset: decision.asset, state: :to_upload, exit_price: exit_price, decision: decision) if exit_price
        end
      end

      # Only another "keep" rewrites the words: waiting or buying more leaves them.
      def in_words(portfolio, held, latest)
        portfolio.decisions.words_owner.latest_per_asset.includes(:asset)
                 .select { |decision| decision.exit_note.present? && held.include?(decision.asset) && !latest[decision.asset_id].settled_sale? }
                 .map { |decision| Item.new(asset: decision.asset, state: :in_words, exit_price: nil, decision: decision) }
      end
    end
  end
end
