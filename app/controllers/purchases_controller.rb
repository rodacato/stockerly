class PurchasesController < AuthenticatedController
  QUESTIONS = { "debt" => %w[no yes], "savings" => %w[yes no], "horizon" => %w[long middle short] }.freeze

  before_action :load_portfolio

  def new
    @symbols = chosen(params[:symbols])
    @found = search if params[:q].present?
    return @choosing = true if @symbols.empty? || params[:q].present? || params[:elegir]

    stale = stale_symbol
    return choose_again(stale) if stale

    render :questions if @portfolio.before_buying.blank? || params[:preguntas]
  end

  def answer
    answers = QUESTIONS.to_h { |question, options| [ question, options.find { |option| option == params[question] } ] }
    @symbols = chosen(params[:symbols])

    if answers.values.all?
      @portfolio.update!(before_buying: answers)
      # nosemgrep: avoid-redirect -- Fixed route; the symbols come from the catalogue.
      redirect_to new_purchase_path(symbols: @symbols)
    else
      @missing = true
      render :questions, status: :unprocessable_content
    end
  end

  def preview = plan(dry_run: true)
  def create = plan(dry_run: false)

  private

  def load_portfolio
    @portfolio = current_user.portfolio
    @held = @portfolio.open_positions.includes(:asset).map(&:asset).reject(&:asset_type_fixed_income?).uniq.sort_by(&:symbol)
  end

  def chosen(symbols) = Asset.where(symbol: Array(symbols).map(&:to_s)).where.not(asset_type: :fixed_income).order(:symbol).pluck(:symbol)

  def stale_symbol
    Asset.where(symbol: @symbols).order(:symbol).find { |asset| !asset.current_price || !Trading::Domain::QuoteFreshness.current?(asset) }&.symbol
  end

  def choose_again(stale)
    @choosing = true
    flash.now[:alert] = t("market.show.rechazo.stale_price", symbol: stale)
  end

  def search
    Trading::UseCases::SearchCatalogue.call(user: current_user, query: params[:q]).pluck(:asset)
                                      .reject { |asset| asset.asset_type_fixed_income? || @held.include?(asset) }
  end

  def plan(dry_run:)
    @lines = params.permit(lines: {}).to_h.fetch(:lines, {}).transform_values { |line| line.is_a?(Hash) ? line.slice("amount", "exit_price", *Trading::Domain::SeenPrice::FIELDS.map(&:to_s)) : {} }
    @symbols = chosen(@lines.keys)
    dry_run ||= !seen?(@lines)
    result = Trading::UseCases::PlanPurchase.call(portfolio: @portfolio, lines: @lines, params: params.permit(:reason, :exit_note).to_h,
                                                    form_key: params[:form_key].to_s, dry_run: dry_run)
    return refuse(result) if result.failure?
    return redirect_to(decisions_path, notice: t("purchases.new.guardada")) unless dry_run

    @effects = helpers.purchase_effects(@portfolio, result.value!)
    @changed = action_name == "create"
    render :new
  end

  def seen?(lines) = params[:seen] == helpers.amounts_key(lines)

  def refuse(result)
    case result
    in Dry::Monads::Failure[ :validation, errors ]
      @errors = errors
      render :new, status: :unprocessable_content
    in Dry::Monads::Failure[ :stale_price, symbol ]
      redirect_to new_purchase_path, alert: t("market.show.rechazo.stale_price", symbol: symbol)
    in Dry::Monads::Failure[ :nothing_chosen, _ ]
      redirect_to new_purchase_path, alert: t("purchases.new.elige_una")
    end
  end
end
