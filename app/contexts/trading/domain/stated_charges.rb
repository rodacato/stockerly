module Trading
  module Domain
    # His automatic purchases against the ones a month's statement lists. A provider does not
    # mention a charge that failed, so its absence is all there is to see.
    class StatedCharges
      # A holiday moves the charge a day, and the purchase settles some days later.
      SETTLES = (-1..5)

      Missing = Data.define(:purchase, :due_on)

      def initialize(month, scheduled)
        @month = month
        @due = scheduled.flat_map { |purchase| purchase.due_in(month.period_start..(month.period_end - SETTLES.last)).map { |date| Missing.new(purchase: purchase, due_on: date) } }.sort_by(&:due_on)
      end

      def due? = @due.any?

      def missing
        left = @month.purchases.map { |made| [ made["issuer"], Date.iso8601(made["on"]) ] }

        @due.reject do |charge|
          index = left.index { |issuer, on| issuer == charge.purchase.issuer && SETTLES.cover?((on - charge.due_on).to_i) }
          left.delete_at(index) if index
        end
      end
    end
  end
end
