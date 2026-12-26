class DecisionsController < AuthenticatedController
  def index
    @decisions = Trading::UseCases::LoadDecisions.call(user: current_user)
  end
end
