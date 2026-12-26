class MarketController < AuthenticatedController
  def show
    asset = Asset.find_by(symbol: params[:symbol].upcase)
    return render_unknown(params[:symbol].upcase) unless asset

    Usage.record("asset.opened", screen: "activo", from: params[:from].presence || "direct")
    # nosemgrep: avoid-redirect -- Fixed route; the symbol comes from the catalogue.
    return redirect_to market_asset_numbers_path(asset.symbol) if asset.asset_type_fixed_income?

    @view = Trading::UseCases::LoadAssetDecision.call(user: current_user, asset: asset)
    @risks = MarketData::Queries::RiskSheet.call(asset, held: @view[:holding].present?)
    @risk = @risks.risks.find { |risk| risk.key == params[:riesgo] }
    @mode = AssetDecisionsController::FORMS.find { |form| form == params[:decidir] }
  end

  def numbers
    result = MarketData::UseCases::LoadAssetDetail.call(symbol: params[:symbol], range: params[:range])

    case result
    in Dry::Monads::Success(data)
      @asset = data[:asset]
      @presenter = data[:presenter]
      @has_fundamentals = data[:has_fundamentals]
      @has_statements = data[:has_statements]
      @yield_data = data[:yield_data]
      @price_histories = data[:price_histories] || []
      @chart_range = data[:chart_range]
      @pe_history = data[:pe_history]
      @dividends = data[:dividends] || []
      @company_overview = data[:company_overview]
      @recent_observations = data[:recent_observations]
      @state = data[:state]
      @state_source = data[:state_source]
      @market_context = data[:market_context]
      @day_change = data[:day_change]
      @news = data[:news] || []
      @next_earnings = data[:next_earnings]
      @reading = data[:reading]
      @range_52w = data[:range_52w]
      @signals = data[:signals] || []
      @layers = data[:layers]
      @indicator_series = data[:indicator_series]

      # ADR-002 forbids MarketData reading Trading or Alerts, so the user-side
      # readings are composed here from their own contexts.
      @position_data = Trading::UseCases::LoadAssetPosition.call(user: current_user, asset: @asset)
      @holding = @position_data.present?
      @returns = if @holding && current_user.portfolio
                   Trading::Domain::PositionReturns.new(current_user.portfolio, @asset,
                                                        currency: current_user.preferred_currency)
      end
      @asset_rules = Alerts::UseCases::LoadAssetRules.call(user: current_user, symbol: @asset.symbol)
      @is_watchlisted = current_user.watchlist_items.exists?(asset_id: @asset.id)
      @anchors = Trading::UseCases::LoadAssetAnchors.call(
        asset: @asset, position_data: @position_data, rules: @asset_rules
      )
    in Dry::Monads::Failure[ :not_found, _ ]
      render_unknown(params[:symbol].to_s.upcase)
    end
  end

  # CKP-7: a read no longer enqueues. The reader asks, and the block swaps
  # itself in when MarketData::Handlers::BroadcastFundamentalsUpdate fires.
  def request_fundamentals
    asset = Asset.find_by!(symbol: params[:symbol].upcase)
    pending = MarketData::UseCases::RequestFundamentalSync.call(asset: asset)

    render turbo_stream: turbo_stream.replace(
      "asset_fundamentals_#{asset.id}",
      partial: "market/fundamentals_block",
      locals: { asset: asset, presenter: nil, has_fundamentals: false, pending: pending }
    )
  end

  def statements_tab
    @asset = Asset.find_by!(symbol: params[:symbol].upcase)
    render layout: false
  end

  # The frame is empty until this responds, so nothing reaches TradingView
  # until the reader asks (D66). That is also why the usage metric #606 owes
  # is written here: the request IS the mount.
  def tradingview
    @asset = Asset.find_by!(symbol: params[:symbol].upcase)
    raise ActiveRecord::RecordNotFound unless helpers.tradingview_available?(@asset)

    SystemLog.create!(task_name: "TradingView Chart", module_name: "tradingview",
                     severity: :success, error_message: @asset.symbol)
    render layout: false
  end

  private

  # D125: offer the listing Yahoo has under this exact symbol. A near match is
  # a different asset, and a symbol too short to search is simply not offered.
  def render_unknown(symbol)
    @symbol = symbol
    result = Administration::UseCases::Assets::SearchTicker.call(query: symbol)
    @yahoo_failed = result.failure? && result.failure.first != :validation
    @listing = result.value!.find { |listing| listing[:symbol].casecmp?(symbol) } if result.success?
    render :unknown, status: :not_found
  end
end
