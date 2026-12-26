class SavedLinksController < AuthenticatedController
  prepend_before_action :remember, only: :new

  # Shows what is about to be saved and writes nothing.
  def new
    session.delete(:saved_link)
    @link = typed
    @valid = SavedLink.web?(@link["url"]) && @link["url"].size <= SavedLink::LONGEST[:url]
    @choices = choices
  end

  def create
    case Trading::UseCases::SaveLink.call(portfolio: current_user.portfolio, params: typed.merge("symbol" => params[:symbol].to_s))
    in Dry::Monads::Success(link)
      redirect_to market_asset_path(link.asset.symbol, anchor: "guardaste"), notice: t(".guardado")
    in Dry::Monads::Failure[ :validation, errors ]
      @link = typed
      @valid = !errors.key?(:url)
      @errors = errors
      @choices = choices
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    link = current_user.portfolio.saved_links.find(params.expect(:id))
    link.destroy!
    # nosemgrep: avoid-redirect -- Fixed route; the symbol comes from the catalogue.
    redirect_to market_asset_path(link.asset.symbol), notice: t(".quitado")
  end

  def bookmark = @address = new_saved_link_url

  private

  def remember
    keep_link(typed) unless current_user && !stale_session?
  end

  def stale_session?
    now = Time.current.to_i
    now - session[:last_activity_at].to_i > INACTIVITY_TIMEOUT || now - session[:session_started_at].to_i > ABSOLUTE_TIMEOUT
  end

  # A long address is refused, never cut: half of one leads somewhere else.
  def typed
    sent = params.permit(:url, :title, :quote).to_h.transform_values { |text| text.to_s.scrub("").delete("\u0000").strip }
    { "url" => sent["url"].to_s, "title" => sent["title"].to_s.first(SavedLink::LONGEST[:title]), "quote" => sent["quote"].to_s.first(SavedLink::LONGEST[:quote]) }
  end

  # What he holds goes first, then what he follows: the whole catalogue is too long to pick from.
  def choices
    held = groupable(Asset.where(id: current_user.portfolio.open_positions.select(:asset_id)))
    followed = groupable(current_user.watched_assets) - held
    @chosen = params[:symbol].presence || (held + followed).find { |asset| "#{@link["title"]} #{@link["quote"]}".match?(/\b#{Regexp.escape(asset.name)}\b/i) }&.symbol
    { t("saved_links.new.tienes") => held, t("saved_links.new.otras") => followed }
      .transform_values { |group| group.map { |asset| [ "#{asset.name} (#{asset.symbol})", asset.symbol ] } }.reject { |_, group| group.empty? }
  end

  def groupable(assets) = assets.where.not(asset_type: %i[fixed_income index]).order(:name).to_a
end
