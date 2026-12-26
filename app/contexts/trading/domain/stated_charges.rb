module Trading
  module Domain
    # His automatic purchases against the ones a month's statement lists. A provider does not
    # mention a charge that failed, so its absence is all there is to see.
    class StatedCharges
      # A holiday moves the charge a day, and the purchase settles some days later.
      SETTLES = (-1..5)
      # Only whole titles are bought, so a bit less than what was scheduled is spent.
      ONE_TITLE = { "CETES" => 20, "BONDDIA" => 20, "UDIBONO" => 1_000 }.freeze

      Charge = Data.define(:purchase, :due_on) do
        def short_by(made) = purchase.amount - made["amount"].to_d

        def made_by?(made)
          made["issuer"] == purchase.issuer && SETTLES.cover?((Date.iso8601(made["on"]) - due_on).to_i) && short_by(made).between?(0, ONE_TITLE.fetch(purchase.issuer))
        end
      end

      # The last days of a month may still settle in the next one, whose statement covers them.
      attr_reader :until

      def initialize(month, scheduled, previous: nil)
        previous = nil unless previous&.period_end == month.period_start.yesterday
        @until = month.period_end - SETTLES.last
        @from = previous ? previous.period_end - SETTLES.last + 1 : month.period_start
        @made = [ previous, month ].compact.flat_map(&:purchases)
        dates = (previous || month).period_start..month.period_end
        @charges = scheduled.flat_map { |purchase| charges_of(purchase, dates) }.sort_by(&:due_on)
      end

      def due? = reported.any?
      def missing = reported.reject { |charge| matched.include?(charge) }
      def settled?(purchase, due_on) = due_on <= @until || matched.include?(Charge.new(purchase: purchase, due_on: due_on))

      private

      def reported = @charges.select { |charge| charge.due_on.between?(@from, @until) }

      # Before he wrote it down, nobody knows whether it was already scheduled.
      def charges_of(purchase, dates)
        purchase.due_in(dates).select { |date| date >= LocalDay.of(purchase.created_at) }.map { |date| Charge.new(purchase: purchase, due_on: date) }
      end

      # Each purchase answers for one charge, and as many charges as possible get theirs.
      def matched
        @matched ||= @charges.each_with_object({}) { |charge, taken| place(charge, taken, Set.new) }.values.to_set
      end

      def place(charge, taken, tried)
        candidates(charge).any? do |index|
          next false unless tried.add?(index)
          next false if taken.key?(index) && !place(taken[index], taken, tried)

          taken[index] = charge
        end
      end

      def candidates(charge)
        @made.each_index.select { |index| charge.made_by?(@made[index]) }.sort_by { |index| charge.short_by(@made[index]) }
      end
    end
  end
end
