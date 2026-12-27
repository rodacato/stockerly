# First boot: note something he already owns, choose how to be told, protect the account, land on Hoy.
class OnboardingController < AuthenticatedController
  layout "onboarding"

  STEPS = 3

  skip_before_action :redirect_to_onboarding
  before_action :require_not_onboarded

  def start
    load_start
  end

  def note_holding
    symbol = params[:asset_symbol].to_s
    Administration::UseCases::Assets::TrackMissingSymbols.call(symbols: [ symbol ], user: current_user) if notable?(symbol)

    case Trading::UseCases::ExecuteTrade.call(user: current_user, params: holding_params)
    in Dry::Monads::Success(trade)
      redirect_to onboarding_notices_path, notice: t(".anotada", name: trade.asset.name)
    in Dry::Monads::Failure[ :validation, errors ]
      reject(errors.map { |field, messages| "#{t("onboarding.start.campos.#{field}", default: "")} #{messages.first}".strip }.to_sentence)
    in Dry::Monads::Failure
      reject(t(".no_se_pudo"))
    end
  end

  def notices
    @preferences = current_user.alert_preference
    @queue_attended = HealthMetrics.queue_attended?
  end

  def security; end

  def finish
    Identity::UseCases::CompleteOnboarding.call(user: current_user)
    Administration::UseCases::Onboarding::LaunchInitialSync.call(user: current_user)
    redirect_to dashboard_path
  end

  private

  def load_start
    @catalog = Administration::Domain::AssetCatalog.all.except(:fixed_income)
    @noted = current_user.portfolio&.open_positions&.includes(:asset)&.map { |position| position.asset.name }.to_a
    @noted << t("onboarding.start.ahorro") if current_user.portfolio&.savings_statements&.exists?
  end

  def reject(message)
    @error = message
    load_start
    render :start, status: :unprocessable_content
  end

  def notable?(symbol) = Administration::Domain::AssetCatalog.all.except(:fixed_income).values.flatten.pluck(:symbol).include?(symbol)

  def holding_params = params.permit(:asset_symbol, :shares, :price_per_share, :executed_at).to_h.merge(side: "buy")

  def require_not_onboarded
    redirect_to dashboard_path if current_user.onboarded?
  end
end
