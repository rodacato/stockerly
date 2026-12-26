module PurchasesHelper
  # Symbol => what that line changes, plus the whole purchase in pesos.
  def purchase_effects(portfolio, split)
    pesos = split.map { |line| Trading::Domain::PurchaseEffect.pesos(portfolio, line.asset, line.amount) }
    total = pesos.sum if pesos.all?
    lines = split.to_h do |line|
      [ line.asset.symbol, Trading::Domain::PurchaseEffect.call(portfolio: portfolio, asset: line.asset, amount: line.amount, total: total) ]
    end
    { total: total, lines: lines }
  end

  # The amounts the shown effects belong to.
  def amounts_key(lines) = lines.transform_values { |line| line["amount"].to_s.strip }.sort.to_json

  def effect_sentences(effect, asset)
    [
      effect.worst_fall && t("purchases.new.efecto.caida", percent: effect.worst_fall.round, amount: number_with_precision(effect.at_worst, precision: 0, delimiter: ","), currency: asset.currency),
      effect.weight && t("purchases.new.efecto.peso", symbol: asset.symbol, percent: effect.weight.round),
      effect.pesos && t("purchases.new.efecto.pesos", amount: number_with_precision(effect.pesos, precision: 0, delimiter: ",")),
      effect.paid && t("purchases.new.efecto.promedio", from: plain_price(effect.paid), to: plain_price(effect.new_paid), currency: asset.currency)
    ].compact
  end

  def before_buying_notes(answers)
    [
      (t("purchases.new.nota.debt") if answers["debt"] == "yes"),
      (t("purchases.new.nota.savings") if answers["savings"] == "no"),
      (t("purchases.new.nota.horizon") if answers["horizon"] == "short")
    ].compact
  end

  def line_error(errors, field, typed)
    message = errors&.dig(field)&.first
    return unless message

    typed.blank? ? t("market.show.falta.#{field}") : t("market.show.error.#{field}", message: message)
  end
end
