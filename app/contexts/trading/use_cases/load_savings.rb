module Trading
  module UseCases
    # Ahorro en pesos: the last month he loaded, and what matures next.
    class LoadSavings < SimpleUseCase
      PUBLISHED_AFTER = 5

      def call(portfolio:)
        statements = portfolio.savings_statements.order(period_end: :desc, id: :desc)
        latest = statements.first
        scheduled = portfolio.scheduled_purchases.includes(:charges).order(:id).to_a
        return { month: nil, months: [], scheduled: scheduled, typed: typed?(portfolio) } unless latest

        months = statements.to_a
        calendar = Domain::SavingsCalendar.new(latest)
        { month: latest, months: months, scheduled: scheduled, maturities: calendar.ahead, matured: calendar.behind.sum(&:amount), kinds: kinds(latest),
          inflation: Domain::SavingsAgainstInflation.call(latest.lots), next_month: next_month(latest), following: latest.period_end.next_day,
          charges: Domain::StatedCharges.new(latest, scheduled, previous: months.second) }
      end

      private

      # CETES typed in by hand live with the positions, not in a statement.
      def typed?(portfolio) = portfolio.open_positions.joins(:asset).merge(Asset.asset_type_fixed_income).exists?

      # The provider takes a few days to publish the month that ended.
      def next_month(latest)
        ended = (LocalDay.today - PUBLISHED_AFTER).beginning_of_month.yesterday
        ended if latest.period_end < ended
      end

      def kinds(month) = month.lots.group_by(&:issuer).map { |issuer, lots| { issuer: issuer, value: lots.sum(&:value) } }.sort_by { |kind| -kind[:value] }
    end
  end
end
