class ScheduledPurchasesController < AuthenticatedController
  def create
    purchase = portfolio.scheduled_purchases.new(issuer: params[:issuer], amount: Trading::Domain::TypedPrice.parse(params[:amount], scale: 2), **rhythm)
    return redirect_to savings_path(ver: "cargos"), notice: t(".guardado") if purchase.save

    @draft = purchase
    @savings = Trading::UseCases::LoadSavings.call(portfolio: portfolio)
    render "savings/show", status: :unprocessable_content
  end

  # He says whether one charge went through, because the app cannot know.
  def update
    purchase = portfolio.scheduled_purchases.find(params.expect(:id))
    due = Date.iso8601(params.expect(:due_on))
    raise ActiveRecord::RecordNotFound if due > LocalDay.today || purchase.due_in(due..due).empty?

    happened = params[:happened] == "1"
    purchase.charges.find_or_initialize_by(due_on: due).update!(happened: happened)
    redirect_back_or_to dashboard_path, notice: happened ? t(".paso") : t(".no_paso")
  rescue Date::Error
    raise ActiveRecord::RecordNotFound
  end

  def destroy
    portfolio.scheduled_purchases.find(params.expect(:id)).destroy!
    redirect_to savings_path(ver: "cargos"), notice: t(".borrado")
  end

  private

  def portfolio = current_user.portfolio

  # "w2" is every Tuesday; "m10", the 10th of each month.
  def rhythm
    kind, day = params[:cuando].to_s.match(/\A([wm])(\d{1,2})\z/)&.captures
    { weekday: (day.to_i if kind == "w"), month_day: (day.to_i if kind == "m") }
  end
end
