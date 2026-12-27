class AssetDecisionsController < AuthenticatedController
  FORMS = %w[keep sell wait].freeze

  before_action :set_asset

  def create
    kind = FORMS.find { |form| form == params[:kind] } || raise(ActionController::BadRequest)

    case decide(kind)
    in Dry::Monads::Success(decision)
      redirect_to market_asset_path(@asset.symbol), notice: helpers.saved_decision(decision)
    in Dry::Monads::Failure[ :validation, errors ]
      @view = Trading::UseCases::LoadAssetDecision.call(user: current_user, asset: @asset)
      @mode = kind
      @errors = errors
      render "market/show", status: :unprocessable_content
    in Dry::Monads::Failure[ reason, symbol ]
      redirect_to market_asset_path(@asset.symbol), alert: t("market.show.rechazo.#{reason}", symbol: symbol)
    end
  end

  def settle
    decision = Trading::UseCases::SettleDecision.call(portfolio: current_user.portfolio, decision_id: params[:id])
    go_back notice: decision.buy? ? t("market.show.compra_hecha") : t("market.show.venta_hecha", part: helpers.decision_size(decision)[:part])
  end

  def unsettle
    decision = Trading::UseCases::SettleDecision.call(portfolio: current_user.portfolio, decision_id: params[:id], done: false)
    go_back notice: decision.buy? ? t("market.show.compra_deshecha") : t("market.show.venta_deshecha")
  end

  def drop
    Trading::UseCases::DropPurchase.call(portfolio: current_user.portfolio, decision_id: params[:id])
    go_back notice: t("market.show.compra_cancelada")
  end

  def destroy_exit
    Trading::UseCases::RemoveExitPrice.call(portfolio: current_user.portfolio, exit_price_id: params[:id])
    go_back notice: t("market.show.salida_quitada")
  end

  private

  def go_back(notice:) = redirect_back_or_to(market_asset_path(@asset.symbol), notice: notice)

  def set_asset = @asset = Asset.find_by!(symbol: params.expect(:symbol).upcase)

  def decide(kind)
    context = { portfolio: current_user.portfolio, asset: @asset }
    typed = params.permit(:reason, :exit_price, :exit_note, :part, :days).to_h.symbolize_keys

    case kind
    when "keep" then Trading::UseCases::KeepHolding.call(**context, params: typed.slice(:reason, :exit_price, :exit_note),
                                                                    seen_price: params[:seen_price].to_s, answered: Array(params[:answered]).map(&:to_s))
    when "wait" then Trading::UseCases::WaitOnExit.call(**context, params: typed.slice(:reason, :days))
    when "sell" then Trading::UseCases::PlanSale.call(**context, params: typed.slice(:reason, :part))
    end
  end
end
