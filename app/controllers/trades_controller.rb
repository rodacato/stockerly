class TradesController < AuthenticatedController
  # ADR-011: the use case names the refusal and the copy is the controller's.
  # Only the age limit reads differently per verb, so each verb has its own.
  TRADE_ALERTS = { already_discarded: "ya_eliminado", unauthorized: "no_autorizado", leaves_negative: "venta_depende", bought_again: "volviste_a_comprar" }.freeze

  FLASH_PARTIAL = "shared/flash_message"

  # D11: a real page first. The drawer is a presentation the JS layer adds; if
  # it never runs, this still works.
  def new
    @side = params[:side] == "sell" ? "sell" : "buy"
    @symbol = params[:symbol]
    # Cerrar posición prefills the share count and nothing else. Price and date
    # are what you actually got, and guessing them is exactly what
    # fx_rate_at_execution exists to stop.
    @shares = params[:shares].presence
    @currency = current_user.preferred_currency
    @held = held_position
    @last_split_on = SplitAdjustment.joins(:asset).where(assets: { symbol: @symbol.upcase }).maximum(:ex_date) if @symbol.present?
    @fixed_income_symbols = fixed_income_symbols
  end

  def edit
    return unless (trade = find_trade_or_redirect)

    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.replace(trade, partial: "trades/edit_row", locals: { trade: trade }) }
      format.html { redirect_to movements_path }
    end
  end
  def create
    result = Trading::UseCases::ExecuteTrade.call(user: current_user, params: trade_params.to_h)

    case result
    in Dry::Monads::Success(trade)
      record_capture
      # Two destinations (D11's "Guardar y registrar otro"). Saving alone
      # targets _top, so the response navigates and the sheet goes with it;
      # saving-and-another stays in the frame and comes back empty, because
      # the point is entering the next movement without re-opening anything.
      if params[:and_another].present?
        render_another(trade)
      else
        redirect_to movements_path, notice: trade_notice(trade)
      end
    in Dry::Monads::Failure[ :validation, errors ]
      respond_with_alert(errors.values.flatten.first, fallback: movements_path)
    in Dry::Monads::Failure[ :insufficient_shares, _ ]
      respond_with_alert(t("trades.errores.titulos_insuficientes"), fallback: movements_path)
    in Dry::Monads::Failure[ :missing_fx_rate, currency ]
      respond_with_alert(t("trades.errores.tc_faltante", currency: currency), fallback: movements_path)
    in Dry::Monads::Failure[ _, _ ]
      redirect_to movements_path, alert: t("trades.errores.portafolio_no_encontrado")
    end
  end


  # Inline delete-confirm row replaces the trade row when the user clicks
  # delete. Lets the destroy action run without a JS confirm() dialog,
  # which is hostile on mobile and inconsistent with the Stockerly-2.0
  # design language.
  def confirm_destroy
    return unless (trade = find_trade_or_redirect)

    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.replace(trade, partial: "trades/confirm_delete_row", locals: { trade: trade }) }
      format.html { redirect_to movements_path }
    end
  end

  def update
    result = Trading::UseCases::UpdateTrade.call(
      user: current_user,
      params: update_trade_params.to_h.merge(trade_id: params[:id].to_i)
    )

    case result
    in Dry::Monads::Success
      redirect_to movements_path, notice: t("trades.flash.actualizado"), status: :see_other
    in Dry::Monads::Failure[ :validation, errors ]
      respond_with_alert(errors.values.flatten.first, fallback: movements_path)
    in Dry::Monads::Failure[ tag, _ ]
      respond_with_alert(update_alert(tag), fallback: movements_path)
    end
  end

  def destroy
    result = Trading::UseCases::DeleteTrade.call(user: current_user, trade_id: params[:id].to_i)

    case result
    in Dry::Monads::Success
      redirect_to movements_path, notice: t("trades.flash.eliminado"), status: :see_other
    in Dry::Monads::Failure[ tag, _ ]
      respond_with_alert(destroy_alert(tag), fallback: movements_path)
    end
  end

  private

  def movements_path = holdings_path(lista: 1, todas: params[:todas].presence, anchor: "compras")
  helper_method :movements_path

  # JTBD #5: seconds from opening the sheet to saving it. Past an hour it was
  # left open, not slow, so it says nothing about capture.
  def record_capture
    seconds = Time.current.to_i - params[:opened_at].to_i
    Usage.record("trade.created", screen: "movimiento", seconds: seconds) if params[:opened_at].present? && seconds.between?(1, 3600)
  end

  def update_alert(tag)
    return t("trades.errores.muy_antiguo_editar", dias: Trading::UseCases::UpdateTrade::MAX_EDIT_AGE_DAYS) if tag == :too_old

    t("trades.errores.#{TRADE_ALERTS.fetch(tag, "no_encontrado")}")
  end

  def destroy_alert(tag)
    return t("trades.errores.muy_antiguo_eliminar", dias: Trading::UseCases::DeleteTrade::MAX_DELETE_AGE_DAYS) if tag == :too_old

    t("trades.errores.#{TRADE_ALERTS.fetch(tag, "no_encontrado")}")
  end


  # What the average-cost projection anchors on (#428). Only a buy into a
  # position that already exists has an average to move, and only the symbol the
  # sheet was opened with — the field is free text, so the JS drops the
  # projection the moment it stops matching.
  def held_position
    return nil unless @side == "buy" && @symbol.present?

    asset = Asset.find_by(symbol: @symbol.upcase)
    return nil if asset.nil? || asset.asset_type_fixed_income?

    current_user.portfolio&.open_positions&.find_by(asset_id: asset.id)
  end

  # A fixed-income buy opens a lot with its own maturity (#29), so the sheet
  # asks for the date only when the symbol typed is one of these.
  def fixed_income_symbols
    Asset.asset_type_fixed_income.pluck(:symbol)
  end

  # Six call sites differed only in the message and the non-Turbo fallback.
  def respond_with_alert(message, fallback:)
    respond_to do |format|
      format.turbo_stream { render turbo_stream: flash_stream("alert", message) }
      format.html { redirect_to fallback, alert: message }
    end
  end

  def flash_stream(type, message)
    turbo_stream.prepend("flash_messages", partial: FLASH_PARTIAL,
                         locals: { type: type, message: message })
  end

  def find_trade_or_redirect
    trade = current_user.portfolio&.trades&.find_by(id: params[:id])
    redirect_to movements_path, alert: t("trades.flash.no_encontrado") if trade.nil?
    trade
  end

  def trade_notice(trade)
    saved = t("trades.flash.registrado",
              side: t("trades.flash.side_#{trade.buy? ? "compra" : "venta"}"),
              shares: trade.shares, symbol: trade.asset.symbol)
    [ saved, split_notice(trade) ].compact.join(". ")
  end

  def split_notice(trade)
    since = Trading::Domain::SplitsSince.new(trade.asset, trade.executed_at.to_date)
    t("trades.flash.tras_split", splits: since.splits.map { |split| "#{split.ratio_from}:#{split.ratio_to}" }.to_sentence) if since.any?
  end

  # A fresh sheet inside the frame, keeping the side the user was working in —
  # someone recording several sells is not switching back to buy each time.
  def render_another(trade)
    @side = trade.side
    @symbol = nil
    @currency = current_user.preferred_currency
    @fixed_income_symbols = fixed_income_symbols
    @saved_notice = trade_notice(trade)
    @split_notice = split_notice(trade)

    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.replace("trade_sheet", template: "trades/new") }
      format.html { redirect_to new_trade_path(side: trade.side), notice: @saved_notice }
    end
  end

  def trade_params
    attributes = params.expect(trade: [ :asset_symbol, :side, :shares, :price_per_share, :fee, :executed_at, :currency, :fx_rate_at_execution, :maturity_date ]).to_h
    # Treat empty strings from the form's optional selectors as "not provided"
    # so the contract's `optional(:currency).maybe(...)` rule applies and
    # ExecuteTrade falls back to the asset's native currency.
    attributes["currency"] = nil if attributes["currency"].blank?
    attributes["fx_rate_at_execution"] = nil if attributes["fx_rate_at_execution"].blank?
    attributes
  end

  def update_trade_params
    params.expect(trade: [ :shares, :price_per_share, :fee, :executed_at ])
  end
end
