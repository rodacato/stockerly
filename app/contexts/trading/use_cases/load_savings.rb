module Trading
  module UseCases
    # Ahorro en pesos: the last month he loaded, and what matures next.
    class LoadSavings < SimpleUseCase
      def call(portfolio:)
        months = portfolio.savings_statements.order(period_end: :desc, id: :desc).to_a
        latest = months.first
        return { month: nil, months: [] } unless latest

        { month: latest, months: months, maturities: Domain::SavingsCalendar.new(latest).ahead, kinds: kinds(latest) }
      end

      private

      def kinds(month) = month.lots.group_by(&:issuer).map { |issuer, lots| { issuer: issuer, value: lots.sum(&:value) } }.sort_by { |kind| -kind[:value] }
    end
  end
end
