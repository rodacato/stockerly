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
      def self.checked_until(month) = month.period_end - SETTLES.last

      def self.settled?(month, purchase, due_on)
        checked_until(month) >= due_on || month.purchases.any? { |made| Charge.new(purchase: purchase, due_on: due_on).made_by?(made) }
      end

      attr_reader :until

      def initialize(month, scheduled, previous: nil)
        previous = nil unless previous&.period_end == month.period_start.yesterday
        @months = [ previous, month ].compact
        @from = previous ? self.class.checked_until(previous).next_day : month.period_start
        @until = self.class.checked_until(month)
        @charges = scheduled.flat_map { |purchase| charges_of(purchase) }.sort_by(&:due_on)
      end

      def due? = @charges.any? { |charge| asked?(charge) }

      # Last month's charges take their own purchases first, so none is counted twice.
      def missing
        left = @months.flat_map(&:purchases)

        @charges.reject do |charge|
          made = left.select { |purchase| charge.made_by?(purchase) }.min_by { |purchase| charge.short_by(purchase) }
          left.delete_at(left.index(made)) if made
        end.select { |charge| asked?(charge) }
      end

      private

      def charges_of(purchase)
        purchase.due_in(@months.first.period_start..@until).map { |date| Charge.new(purchase: purchase, due_on: date) }
      end

      # Before he wrote it down, nobody knows whether it was already scheduled.
      def asked?(charge) = charge.due_on >= [ @from, LocalDay.of(charge.purchase.created_at) ].max
    end
  end
end
