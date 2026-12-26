module TodayHelper
  FALL_STYLES = {
    near: "bg-fall-near text-fall-near-fg",
    mild: "bg-fall-mild text-fall-mild-fg",
    sharp: "bg-fall-sharp text-fall-sharp-fg",
    deep: "bg-fall-deep text-fall-deep-fg"
  }.freeze

  def fall_style(fall) = FALL_STYLES.fetch(fall&.band, "bg-bg-muted text-fg-subtle")

  def fall_percent(fall)
    return t("today.sin_dato") unless fall

    rounded = fall.percent.round
    rounded.zero? ? "0%" : "−#{rounded}%"
  end

  def plain_price(amount) = number_with_precision(amount, precision: 2, delimiter: ",", strip_insignificant_zeros: true)

  def plain_gain(amount, currency)
    return t("today.sin_precio") if amount.nil?

    size = { amount: number_with_precision(amount.abs, precision: 0, delimiter: ","), currency: currency }
    amount.negative? ? t("today.pierdes", **size) : t("today.ganas", **size)
  end

  def result_sentence(result)
    usd, mxn = result.values_at("USD", "MXN")
    connector = usd.negative? == mxn.negative? ? "y" : "pero"
    t("today.resultado.#{connector}", usd: plain_gain(usd, "USD"), mxn: plain_gain(mxn, "MXN").downcase_first)
  end

  def exits_sentence(row)
    return t("today.falta_vender") if row.agreed_sale
    return t("today.falta_respuesta") if row.pending?
    return t("today.ya_vendida") if row.last&.settled_sale?
    return t("today.sin_salida") if row.exits.empty?

    snoozed = row.exits.find(&:snoozed?)
    return t("today.esperas", hasta: l(snoozed.snoozed_until, format: "%-d %b")) if snoozed

    t("today.sales", when: row.exits.map { |exit_price| exit_condition(exit_price) }.join(" o "))
  end

  def exit_condition(exit_price)
    side, price = exit_price.is_a?(Decision) ? [ exit_price.exit_side, exit_price.exit_price ] : [ exit_price.side, exit_price.price ]
    t("today.salida.#{side}", price: plain_price(price), currency: exit_price.asset.currency)
  end

  def upcoming_day(event)
    event[:days].zero? ? t("today.hoy") : l(event[:date], format: "%-d %b")
  end
end
