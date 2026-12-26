class SavingsController < AuthenticatedController
  def show
    @savings = Trading::UseCases::LoadSavings.call(portfolio: current_user.portfolio)
  end
end
