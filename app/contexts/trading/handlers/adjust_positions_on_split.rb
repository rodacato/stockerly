module Trading
  module Handlers
    class AdjustPositionsOnSplit
      FACTS = %i[asset_id ex_date ratio_from ratio_to].freeze

      def self.async? = true

      def self.call(event)
        facts = FACTS.index_with { |name| event.is_a?(Hash) ? event[name] : event.public_send(name) }
        # A payload enqueued before the event carried facts has none of them.
        return if facts.each_value.any?(&:blank?)

        Domain::SplitAdjuster.new(**facts).adjust!
        rebuild_outdated(facts[:asset_id])
      end

      # At once, or the past would be missing until the snapshots of the night.
      def self.rebuild_outdated(asset_id)
        Portfolio.where(id: Trade.kept.where(asset_id: asset_id).select(:portfolio_id)).find_each do |portfolio|
          first = portfolio.snapshots.where(outdated: true).minimum(:date)
          UseCases::RebuildSnapshots.call(portfolio: portfolio, from: first, outdated_only: true) if first
        end
      end
      private_class_method :rebuild_outdated
    end
  end
end
