class HoldingsController < AuthenticatedController
  def index
    @holdings = Trading::UseCases::LoadHoldings.call(user: current_user, all_buys: params[:todas].present?)
  end
end
