module Trading
  module Domain
    # What lets a trade be recognised when its own export is uploaded again. One typed
    # by hand has no id of a broker, so it is told by when this instance saved it.
    class TradeIdentity
      PREFIX = "stockerly-".freeze

      def self.of(trade) = trade.external_id.presence || "#{PREFIX}#{trade.created_at.utc.strftime("%Y%m%d%H%M%S%6N")}-#{trade.id}"

      def self.known(portfolio, ids)
        taken = portfolio.trades.kept.where(external_id: ids).pluck(:external_id)
        return taken.to_set unless ids.any? { |id| id.start_with?(PREFIX) }

        taken.to_set.merge(portfolio.trades.kept.where(external_id: [ nil, "" ]).map { |trade| of(trade) })
      end
    end
  end
end
