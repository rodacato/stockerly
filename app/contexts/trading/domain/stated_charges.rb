module Trading
  module Domain
    # His automatic purchases against the ones a month's statement lists. A provider does not
    # mention a charge that failed, so its absence is all there is to see.
    class StatedCharges
      # A holiday moves the charge a day, and the purchase settles some days later.
      SETTLES = (-1..5)
      # Only whole titles are bought, so a bit less than what was scheduled is spent.
      ONE_TITLE = { "CETES" => 20, "BONDDIA" => 20, "UDIBONO" => 1_000 }.freeze

      Missing = Data.define(:purchase, :due_on)

      # The last days of a month may still settle in the next one, whose statement covers them.
      def self.checked_until(month) = month.period_end - SETTLES.last

      def initialize(month, scheduled, previous: nil)
        previous = nil unless previous&.period_end == month.period_start.yesterday
        @made = [ previous, month ].compact.flat_map(&:purchases)
        @from = previous ? self.class.checked_until(previous).next_day : month.period_start
        @until = self.class.checked_until(month)
        @due = scheduled.flat_map { |purchase| due_of(purchase) }.sort_by(&:due_on)
      end

      attr_reader :until

      def due? = @due.any?

      def missing
        left = @made.dup

        @due.reject do |charge|
          index = left.index { |made| made_for?(charge, made) }
          left.delete_at(index) if index
        end
      end

      private

      # Before he wrote it down, nobody knows whether it was already scheduled.
      def due_of(purchase)
        purchase.due_in([ @from, LocalDay.of(purchase.created_at) ].max..@until).map { |date| Missing.new(purchase: purchase, due_on: date) }
      end

      def made_for?(charge, made)
        wanted = charge.purchase
        short = wanted.amount - made["amount"].to_d
        made["issuer"] == wanted.issuer && SETTLES.cover?((Date.iso8601(made["on"]) - charge.due_on).to_i) && short.between?(0, ONE_TITLE.fetch(wanted.issuer))
      end
    end
  end
end
