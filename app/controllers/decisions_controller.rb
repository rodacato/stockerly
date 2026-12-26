class DecisionsController < AuthenticatedController
  def index
    @decisions = Trading::UseCases::LoadDecisions.call(user: current_user)
    @old_rules = current_user.alert_rules.exists?
  end

  def show
    @decision = decision
    @result = Trading::Domain::DecisionResult.call(@decision)
  end

  # The owner says they have looked at it, so Hoy stops bringing it up.
  def update
    decision.update!(reviewed_at: Time.current)
    redirect_to decisions_path, notice: t(".revisada")
  end

  private

  def decision = current_user.portfolio.decisions.reviewable.includes(:asset).find(params.expect(:id))
end
