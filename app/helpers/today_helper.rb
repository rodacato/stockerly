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

  # The dollar is named when it moved the peso figure, or the two do not add up to the reader.
  def outcome_sentence(outcome)
    "#{t("today.contra_lo_pagado", outcome: plain_gain(outcome.usd, "USD"))} #{pesos_sentence(outcome)}"
  end

  def pesos_sentence(outcome)
    pesos = t("today.en_pesos", outcome: plain_gain(outcome.mxn, "MXN").downcase_first)
    outcome.dollar ? "#{pesos} #{t("today.dolar.#{outcome.dollar}")}" : pesos
  end

  def exits_sentence(row)
    return t("today.falta_vender") if row.agreed_sale
    return t("today.falta_respuesta") if row.pending?
    return t("today.ya_vendida") if row.sold
    return t("today.sin_salida") if row.exits.empty?

    snoozed = row.exits.find(&:snoozed?)
    return t("today.esperas", hasta: l(snoozed.snoozed_until, format: "%-d %b")) if snoozed

    t("today.sales", when: row.exits.map { |exit_price| exit_condition(exit_price) }.join(" o "))
  end

  def today_title(today)
    return t("today.show.estado.sin_precios") if today[:state] == :first_prices && !HealthMetrics.queue_attended?

    t("today.show.estado.#{today[:state]}", count: today.values_at(:pending, :sales, :purchases, :questions).sum(&:size))
  end

  # Hoy in a few lines, for the summary: what waits for him first, then the market and what he holds.
  def today_lines(today, notices)
    lines = waiting_lines(today)
    lines += today[:landed].map { |maturity| landed_sentence(maturity) } if lines.empty?
    lines += notices
    lines << (today[:state] == :savings ? t("today.show.ahorro.nada") : watching_sentence(today[:rows])) if lines.empty?
    lines + [ t("today.show.mercado.#{today[:market]&.band || "sin_dato"}"), held_line(today) ].compact
  end

  # The week's: one thing his purchases show, and what is coming.
  def week_lines(today, lesson, notices)
    waiting = waiting_lines(today)
    waiting << t("today.semana.nada_viene") if today[:upcoming].empty?
    [ (lesson_sentence(lesson) if lesson), *waiting, *notices ].compact
  end

  def waiting_lines(today)
    lines = today[:pending].map { |exit_price| t("today.show.aviso_titulo", name: exit_price.asset.name) }
    lines += (today[:sales] + today[:purchases]).map { |decision| agreed_sentence(decision) }
    lines += today[:questions].map { |question| charge_question(question) }
    lines << t("today.show.revisa_broker") if unwatched?(today)
    lines + today[:upcoming].map { |event| "#{upcoming_day(event)}: #{upcoming_sentence(event)}" }
  end

  # Without the amount: this goes through a mail provider and shows on a locked phone.
  def held_line(today)
    return unless today[:outcome]

    [ standing_title(today[:outcome]), (t("today.show.con_precios_viejos") if today[:unsure].any?) ].compact.join(". ")
  end

  def lesson_sentence(lesson)
    data = lesson.data
    case lesson.kind
    when :leaning then t("today.semana.recargado", percent: data[:percent], sector: sector_label(data[:sector]))
    when :elsewhere then index_sentence(data[:index] - data[:mine])
    when :unwritten then data[:total] == 1 ? t("today.semana.sin_porque_la_unica") : t("today.semana.sin_porque", count: data[:count], total: data[:total])
    end
  end

  def index_sentence(difference)
    return t("today.semana.otro_lado.igual") if difference.round.zero?

    difference.positive? ? t("today.semana.otro_lado.mas") : t("today.semana.otro_lado.menos")
  end

  # Something else to answer does not hide that an exit cannot be checked.
  def unwatched?(today) = today[:state] == :unsure || today[:unsure].any? { |row| row.exits.any? }

  def landed_sentence(maturity)
    t("today.show.ahorro.vencio", fecha: l(maturity.on, format: "%-d de %B"), amount: maturity_amount(maturity), issuers: maturity.issuers.to_sentence)
  end

  def charge_question(question)
    t("today.show.ahorro.paso", amount: pesos(question.purchase.amount), issuer: question.purchase.issuer, fecha: l(question.due_on, format: "%A %-d de %B"))
  end

  def upcoming_path(event) = event[:symbol] ? market_asset_path(event[:symbol]) : savings_path

  def upcoming_sentence(event)
    case event[:kind]
    when :savings_maturity then t("today.show.evento.savings_maturity", issuers: event[:maturity].issuers.to_sentence, amount: maturity_amount(event[:maturity]))
    when :charge then t("today.show.evento.charge", issuer: event[:purchase].issuer, amount: pesos(event[:purchase].amount))
    else t("today.show.evento.#{event[:kind]}", symbol: event[:symbol])
    end
  end

  def watching_sentence(rows)
    count = rows.sum { |row| row.exits.size }
    count.zero? ? t("today.show.no_vigilo") : t("today.show.vigilo", count: count)
  end

  def reached_sentence(exit_price)
    asset = exit_price.asset
    size = { price: plain_price(exit_price.price), currency: asset.currency, crossed: plain_price(exit_price.crossed_price) }
    return t("today.show.aviso_detalle", now: plain_price(asset.current_price), **size) if Trading::Domain::QuoteFreshness.current?(asset)

    t("today.show.aviso_viejo", edad: relative_age(asset.price_updated_at, blank: t("today.show.nunca")), **size)
  end

  # Where a reached price will actually be heard, given the switches he has on.
  def notice_channel(user)
    preference = user.alert_preference
    phone = Notifications::Domain::WebPushDelivery.configured?
    email = SiteConfig.enabled?("email_notifications_enabled", default: true)
    return t("today.canal.telefono") if phone && preference&.push && user.push_subscriptions.any?
    return t("today.canal.correo") if email && preference&.urgent_email
    return t("today.canal.sin_avisos") unless phone || email

    safe_join([ t("today.canal.#{phone ? "solo_aqui" : "sin_telefono"}"), link_to(t("today.canal.activar"), settings_path(anchor: "avisos"), class: "underline") ], " ")
  end

  def exit_condition(exit_price)
    side, price = exit_price.is_a?(Decision) ? [ exit_price.exit_side, exit_price.exit_price ] : [ exit_price.side, exit_price.price ]
    t("today.salida.#{side}", price: plain_price(price), currency: exit_price.asset.currency)
  end

  def upcoming_day(event)
    case (event[:date] - LocalDay.today).to_i
    when 0 then t("today.hoy")
    when 1 then t("today.manana")
    else l(event[:date], format: "%-d %b")
    end
  end
end
