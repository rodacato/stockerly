class HoldingsController < AuthenticatedController
  def index
    @holdings = Trading::UseCases::LoadHoldings.call(user: current_user, all_trades: params[:todas].present?)
  end
end
