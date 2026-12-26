class TodayController < AuthenticatedController
  include RecordsOpens

  def show
    @today = Trading::UseCases::LoadToday.call(user: current_user)
  end
end
