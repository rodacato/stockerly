module Trading
  module Domain
    # The rows of a file as the owner reads them before saving. One that looks like a trade he has,
    # or that he deleted before, names that trade and what he can answer: only he knows if it goes in.
    class ImportLines
      ANSWERS = { repeated: %w[mine both], part: %w[mine both], deleted: %w[mine both], other_price: %w[file mine both], other_shares: %w[file mine both], other_day: %w[mine both] }.freeze
      SURELY_THE_SAME = %i[repeated part deleted].freeze

      MOST_PARTS = 8
      # A broker may date a trade when it settles, and a weekend can fall in between.
      MOST_DAYS_APART = 3

      Line = Data.define(:asset, :side, :shares, :price, :currency, :on, :note, :match, :number) do
        def initialize(match: nil, number: nil, **rest) = super

        def doubtful? = note.present?
        # Names both sides, so an answer given over one trade never lands on another.
        def key = "#{number}-#{match.id}"
        def answers = ANSWERS.fetch(note)
        def surely_the_same? = SURELY_THE_SAME.include?(note)
        # The trade of his that this one may be, still counted in what he has.
        def standing_match = (match unless note == :deleted)
      end

      def self.call(...) = new(...).lines

      def initialize(portfolio:, rows:, assets:, file_ids:)
        @rows = rows
        @assets = assets
        trades = portfolio.trades.where(asset: assets.values).order(:executed_at, :id).to_a
        deleted, saved = trades.partition(&:discarded?)
        @saved = saved.reject { |trade| file_ids.include?(TradeIdentity.of(trade)) }
        named, @deleted = deleted.partition { |trade| file_ids.include?(TradeIdentity.of(trade)) }
        @named = named.index_by { |trade| TradeIdentity.of(trade) }
      end

      # The likest pair up first, each kind over all the rows, so none takes the trade of a closer one.
      def lines
        @found = {}.compare_by_identity
        pair_up { |row| equal_to(row) }
        pair_parts
        (1..MOST_DAYS_APART).each { |days| pair_up { |row| other_day_of(row, days) } }
        pair_up { |row| other_price_of(row) }
        pair_up { |row| other_shares_of(row) }
        @rows.map { |row| line(row, *@found[row]) }
      end

      private

      def pair_up = @rows.each { |row| @found[row] ||= yield(row) }

      # An order the broker filled in several parts, which he typed as one.
      def pair_parts
        @rows.reject { |row| @found[row] }.group_by { |row| look_of(row).slice(:asset_id, :side).merge(on: Time.zone.parse(row[:executed_at]).to_date, currency: row[:currency]) }.each_value do |day|
          while (parts, whole = whole_of(day))
            parts.each { |row| @found[row] = [ :part, whole ] }
            day = day.reject { |row| @found[row] }
          end
        end
      end

      # All the rows of a day, or the most of them, that add up to one of his. Past the limit only
      # the whole day is tried, because every combination takes too long.
      def whole_of(day)
        some = day.first(MOST_PARTS)
        groups = some.size.downto(2).flat_map { |count| some.combination(count).to_a }
        [ (day if day.many?), *groups ].compact.each do |parts|
          shares, price = added_up(parts.map { |row| row.values_at(:shares, :price_per_share) })
          whole = TradeLikeness.take(@saved, **look_of(parts.first), shares: shares, price: price, printed: added_up(parts.map { |row| printed(row) }))
          return [ parts, whole ] if whole
        end
        nil
      end

      def added_up(pairs)
        shares = pairs.sum(&:first)
        [ shares, pairs.sum { |count, price| count * price } / shares ]
      end

      def printed(row) = row[:printed] || row.values_at(:shares, :price_per_share)

      # What a cent of the price in the file became in today's shares.
      def cent_of(row) = TradeLikeness::CENT * row[:price_per_share] / printed(row).last

      def equal_to(row)
        look = look_of(row).merge(printed: printed(row))
        if (trade = TradeLikeness.take(@saved, **look)) then [ :repeated, trade ]
        elsif (trade = @named[row[:external_id]] || TradeLikeness.take(@deleted, **look)) then [ :deleted, trade ]
        end
      end

      def other_price_of(row) = TradeLikeness.take_other_price(@saved, **look_of(row))&.then { |trade| [ :other_price, trade ] }

      def other_shares_of(row) = TradeLikeness.take_other_shares(@saved, currency: row[:currency], cent: cent_of(row), **look_of(row))&.then { |trade| [ :other_shares, trade ] }

      def other_day_of(row, days) = TradeLikeness.take_other_day(@saved, days: days, currency: row[:currency], cent: cent_of(row), **look_of(row))&.then { |trade| [ :other_day, trade ] }

      def look_of(row)
        { asset_id: asset_of(row).id, at: Time.zone.parse(row[:executed_at]), side: row[:side], shares: row[:shares], price: row[:price_per_share] }
      end

      def line(row, note = nil, match = nil)
        Line.new(asset: asset_of(row), side: row[:side], shares: row[:shares], price: row[:price_per_share], currency: row[:currency],
                 on: Time.zone.parse(row[:executed_at]).to_date, note: note, match: match, number: row[:line])
      end

      def asset_of(row) = @assets.fetch(row[:asset_symbol].upcase)
    end
  end
end
