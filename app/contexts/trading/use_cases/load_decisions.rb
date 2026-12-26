module Trading
  module UseCases
    # What is open is read from live exits, unmade purchases and the last answer on
    # each holding, so nothing can say it is watched when it is not.
    class LoadDecisions < SimpleUseCase
      JOURNAL = 50
      TO_DO = %i[to_sell to_buy to_answer].freeze

      Item = Data.define(:asset, :state, :exit_price, :decision) do
        def initialize(asset:, state:, exit_price: nil, decision: nil) = super
      end

      def call(user:)
        portfolio = user.portfolio
        return { open: [], journal: [] } unless portfolio

        { open: open_items(portfolio), journal: portfolio.decisions.includes(:asset).newest_first.limit(JOURNAL).to_a }
      end

      private

      def open_items(portfolio)
        held = portfolio.open_positions.includes(:asset).map(&:asset).uniq
        latest = portfolio.decisions.answers.latest_per_asset.where(asset: held).includes(:asset).index_by(&:asset_id)

        items = purchases(portfolio, held) + sales(latest.values) + exits(portfolio, held, latest) + in_words(portfolio, held, latest)
        items.sort_by { |item| [ TO_DO.include?(item.state) ? 0 : 1, item.asset.symbol ] }
      end

      # An exit on something not held yet starts when its purchase is uploaded.
      def purchases(portfolio, held)
        unmade = portfolio.decisions.open_purchases.includes(:asset).map { |decision| Item.new(asset: decision.asset, state: :to_buy, decision: decision) }
        unmade + portfolio.exit_prices.where.not(asset: held).includes(:asset)
                          .select { |exit_price| bought_with(portfolio, exit_price) }
                          .map { |exit_price| Item.new(asset: exit_price.asset, state: :to_upload, exit_price: exit_price) }
      end

      def bought_with(portfolio, exit_price) = portfolio.decisions.buy.exists?(asset: exit_price.asset, settled_at: exit_price.set_at)

      def sales(latest)
        latest.select(&:agreed_sale?).map { |decision| Item.new(asset: decision.asset, state: :to_sell, decision: decision) }
      end

      # One reached and already answered with a sale is told by the sale.
      def exits(portfolio, held, latest)
        portfolio.exit_prices.where(asset: held).includes(:asset).order(:side)
                 .reject { |exit_price| exit_price.pending? && latest[exit_price.asset_id]&.agreed_sale? }
                 .map { |exit_price| Item.new(asset: exit_price.asset, state: state_of(exit_price), exit_price: exit_price) }
      end

      def state_of(exit_price)
        return :to_answer if exit_price.pending?
        return :snoozed if exit_price.snoozed?

        Domain::QuoteFreshness.current?(exit_price.asset) ? :watching : :paused
      end

      # Only another "keep" rewrites the words: waiting or buying more leaves them.
      def in_words(portfolio, held, latest)
        portfolio.decisions.words.latest_per_asset.where(asset: held).includes(:asset)
                 .select { |decision| decision.exit_note.present? && !latest[decision.asset_id]&.sold_all? }
                 .map { |decision| Item.new(asset: decision.asset, state: :in_words, decision: decision) }
      end
    end
  end
end
