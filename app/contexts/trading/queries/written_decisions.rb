module Trading
  module Queries
    # Public read API (ADR-031's 2026-12-26 amendment): what the owner wrote about what he holds
    # and the prices at which he said he would leave, as plain data.
    class WrittenDecisions
      LISTED = 10

      def self.call(symbol: nil, user: User.first)
        portfolio = user&.portfolio
        return { exits: [], entries: [] } unless portfolio

        exits = about(symbol, portfolio.exit_prices.includes(:asset).order(:id))
        entries = about(symbol, portfolio.decisions.includes(:asset).newest_first)
        { exits: exits.map { |exit_price| exit_h(exit_price) }, entries: entries.first(LISTED).map { |decision| entry_h(decision) } }
      end

      def self.about(symbol, records)
        return records if symbol.blank?

        records.select { |record| [ record.asset.symbol, InstrumentLabel.short(record.asset.symbol) ].any? { |known| known.casecmp?(symbol) } }
      end

      def self.exit_h(exit_price)
        { **named(exit_price.asset), side: exit_price.side, price: exit_price.price, reached: exit_price.pending? }
      end

      def self.entry_h(decision)
        { **named(decision.asset), kind: decision.kind, on: LocalDay.of(decision.created_at), reason: decision.reason, exit_note: decision.exit_note,
          part: decision.part, amount: decision.amount, wait_until: decision.wait_until, exit_side: decision.exit_side, exit_price: decision.exit_price }
      end

      def self.named(asset) = { symbol: asset.symbol, name: asset.name, currency: asset.currency }

      private_class_method :about, :exit_h, :entry_h, :named
    end
  end
end
