class DecisionsController < AuthenticatedController
  def index
    @decisions = Trading::UseCases::LoadDecisions.call(user: current_user)
    @old_rules = current_user.alert_rules.exists?
  end
end
