module Assistant
  module Capabilities
    # What the owner wrote, in his own words: why he bought or kept, and what would make him leave.
    class PortfolioDecisions < Capability
      MAX_CHARS = 1_500

      declare "portfolio.decisions", optional: %i[symbol], holdings: true,
                                     description: "What the user wrote about their own decisions: why they bought, kept, waited or sold, " \
                                                  "with dates, what else would make them leave, and the exit prices they set. " \
                                                  "With a symbol, only that one."

      def cards(symbol: nil)
        written = Trading::Queries::WrittenDecisions.call(symbol: symbol)
        [ (exits_card(written[:exits]) if written[:exits].any?), (journal_card(written[:entries]) if written[:entries].any?) ].compact
      end

      private

      def exits_card(exits)
        lines = exits.map do |exit_price|
          line = "#{exit_price[:name]}: #{leaves(exit_price[:side], exit_price[:price], exit_price[:currency])}"
          exit_price[:reached] ? "#{line} #{I18n.t("assistant.cards.ya_llego")}" : line
        end
        card(kind: "exits", title: I18n.t("assistant.cards.tus_salidas"), body: lines.join(" · "))
      end

      def journal_card(entries)
        card(kind: "decisions", title: I18n.t("assistant.cards.lo_que_escribiste"), body: entries.map { |entry| entry_line(entry) }.join(" · "))
      end

      def entry_line(entry)
        parts = [ "#{long_date(entry[:on])}, #{entry[:name]}: #{decided(entry)}" ]
        parts << "“#{entry[:reason]}”" if entry[:reason].present?
        parts << I18n.t("assistant.cards.tambien_dijiste", note: entry[:exit_note]) if entry[:exit_note].present?
        parts << leaves(entry[:exit_side], entry[:exit_price], entry[:currency], key: "salias") if entry[:exit_price] && !entry[:kind].in?(%w[exit_removed])
        parts.join(" ")
      end

      def decided(entry)
        case entry[:kind]
        when "keep" then I18n.t("assistant.cards.decidiste.keep")
        when "buy" then I18n.t("assistant.cards.decidiste.buy", amount: "#{helpers.plain_price(entry[:amount])} #{entry[:currency]}")
        when "sell" then I18n.t("assistant.cards.decidiste.sell", part: I18n.t("market.show.partes.#{entry[:part]}").downcase_first)
        when "wait" then I18n.t("assistant.cards.decidiste.wait", date: long_date(entry[:wait_until]))
        when "buy_dropped" then I18n.t("assistant.cards.decidiste.buy_dropped")
        when "exit_removed" then I18n.t("assistant.cards.decidiste.exit_removed")
        end
      end

      # An old entry keeps the price of its day; the ones in force are in their own card.
      def leaves(side, price, currency, key: "saldrias")
        I18n.t("assistant.cards.#{key}", condition: helpers.t("today.salida.#{side}", price: helpers.plain_price(price), currency: currency))
      end
    end
  end
end
