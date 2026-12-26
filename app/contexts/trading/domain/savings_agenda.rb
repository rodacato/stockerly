module Trading
  module Domain
    # What his savings in pesos bring to Hoy: what matures or gets charged soon, a charge to
    # ask about, and a large amount that matured and may be sitting somewhere.
    class SavingsAgenda
      SOON = 7
      ASK_FOR = 7
      LANDED_FOR = 14
      LARGE = BigDecimal("0.2")

      Question = Data.define(:purchase, :due_on)

      def initialize(portfolio, today: LocalDay.today)
        @today = today
        @month = portfolio.savings_statements.order(:period_end).last
        @purchases = portfolio.scheduled_purchases.order(:id).to_a
      end

      def any? = @month.present? || @purchases.any?
      def upcoming = (maturities + charges).sort_by { |event| event[:date] }

      # Only the last one of each: a week away does not come back as a questionnaire.
      def questions
        @purchases.filter_map do |purchase|
          due = purchase.due_in(first_asked(purchase)...@today).last
          Question.new(purchase: purchase, due_on: due) if due && !stated?(purchase, due) && !purchase.charges.exists?(due_on: due)
        end
      end

      def landed
        return [] unless @month

        calendar.behind(to: @today).select { |maturity| maturity.on >= @today - LANDED_FOR && maturity.amount >= @month.closing_total * LARGE }
      end

      private

      def calendar = SavingsCalendar.new(@month)
      def stated?(purchase, date) = @month.present? && stated_charges.settled?(purchase, date)
      def stated_charges = @stated_charges ||= StatedCharges.new(@month, @purchases)
      def first_asked(purchase) = [ LocalDay.of(purchase.created_at), @today - ASK_FOR ].max

      def maturities
        return [] unless @month

        calendar.ahead(from: @today).select { |maturity| maturity.on <= @today + SOON }
                .map { |maturity| { kind: :savings_maturity, date: maturity.on, days: (maturity.on - @today).to_i, maturity: maturity } }
      end

      def charges
        @purchases.flat_map do |purchase|
          purchase.due_in(@today..@today.next_day).map { |date| { kind: :charge, date: date, days: (date - @today).to_i, purchase: purchase } }
        end
      end
    end
  end
end
