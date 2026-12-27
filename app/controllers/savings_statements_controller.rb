class SavingsStatementsController < AuthenticatedController
  skip_before_action :redirect_to_onboarding, only: :create

  PURPOSE = :savings_month

  # What was previewed comes back signed, so what is saved is what was read.
  def self.sign(month, user) = Rails.application.message_verifier(PURPOSE).generate(month.to_json, purpose: user.id, expires_in: 1.day)

  def create
    month = Rails.application.message_verifier(PURPOSE).verified(params[:mes_leido].to_s, purpose: current_user.id)
    return redirect_to new_trade_import_path(de: "cetesdirecto"), alert: t(".otra_vez") unless month

    statement = Trading::UseCases::SaveSavingsStatement.call(portfolio: current_user.portfolio, month: JSON.parse(month))
    flash.notice = t(".guardado", mes: l(statement.period_end, format: "%B de %Y"))
    redirect_to unless_first_boot(savings_path)
  end

  def destroy
    current_user.portfolio.savings_statements.find(params.expect(:id)).destroy!
    redirect_to savings_path, notice: t(".borrado")
  end
end
