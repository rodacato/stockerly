module Trading
  module UseCases
    # Saves a month read from a statement, in place of the same month if it was there.
    class SaveSavingsStatement < SimpleUseCase
      def call(portfolio:, month:)
        month = month.deep_symbolize_keys

        SavingsStatement.transaction do
          portfolio.savings_statements.where(month.slice(:provider, :period_end)).destroy_all
          portfolio.savings_statements.create!(month.except(:lots)).tap { |statement| statement.lots.create!(month[:lots]) }
        end
      end
    end
  end
end
