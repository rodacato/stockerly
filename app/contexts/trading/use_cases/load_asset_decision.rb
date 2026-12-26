module Trading
  module UseCases
    # The facts and the owner's own words, before deciding on one asset.
    class LoadAssetDecision < SimpleUseCase
      Holding = Data.define(:shares, :paid, :gain, :outcome, :last, :why, :note, :exits)

      def call(user:, asset:)
        portfolio = user.portfolio
        position = portfolio&.open_positions&.includes(:asset, :trades)&.find_by(asset_id: asset.id)
        facts = MarketData::Queries::AssetFundamentals.call(symbol: asset.symbol)

        {
          asset: asset,
          fall: MarketData::Queries::FallsFromHigh.call([ asset ])[asset.id],
          current: asset.current_price.present? && Domain::QuoteFreshness.current?(asset),
          growth: metric(facts, "revenue_growth"),
          earnings_multiple: metric(facts, "pe_ratio"),
          business_as_of: facts&.dig(:as_of),
          next_earnings: MarketData::Queries::UpcomingEarnings.next_for(asset: asset),
          worst_fall: MarketData::Queries::WorstFall.call(asset),
          purchases: portfolio ? portfolio.decisions.open_purchases.where(asset: asset).includes(:asset).newest_first.to_a : [],
          links: portfolio ? portfolio.saved_links.where(asset: asset).newest_first.to_a : [],
          holding: position && holding(portfolio, position)
        }
      end

      private

      def metric(facts, key) = facts&.dig(:metrics)&.find { |row| row[:key] == key }&.dig(:value)

      def holding(portfolio, position)
        asset = position.asset
        written = portfolio.decisions.where(asset: asset).newest_first

        Holding.new(shares: position.shares, paid: position.avg_cost, gain: position.total_gain,
                    outcome: (outcome(portfolio, position) if asset.currency == "USD"),
                    last: written.answers.first, why: written.reasons.first, note: written.words.first&.exit_note,
                    exits: portfolio.exit_prices.where(asset: asset).includes(:asset).order(:side).to_a)
      end

      def outcome(portfolio, position)
        Domain::FxDegradation.new.figure do
          Domain::Outcome.for(portfolio, usd: position.total_gain, mxn: Domain::PositionBreakdown.new(position, currency: "MXN").total.amount) if position.total_gain
        end
      end
    end
  end
end
