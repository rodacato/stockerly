module HoldingsHelper
  def signed_whole(amount)
    rounded = amount.round
    "#{"−" if rounded.negative?}#{"+" if rounded.positive?}#{number_with_delimiter(rounded.abs)}"
  end

  def standing_title(outcome) = t("holdings.index.van.#{standing(outcome.usd)}")

  def worth_sentence(totals)
    percent = totals[:cost].positive? ? totals[:outcome].usd / totals[:cost] * 100 : 0
    t("holdings.index.costo_y_valor", cost: whole(totals[:cost]), worth: whole(totals[:worth]), pesos: whole(totals[:pesos]),
                                      change: t("holdings.index.cambio.#{standing(percent)}", percent: percent.abs.round))
  end

  def elsewhere_result(row)
    return plain_gain(row.gain, "MXN") if row.gain
    return t("holdings.index.no_alcanzaba") if row.ran_out

    t("holdings.index.falta_dato", fecha: l(row.missing_on, format: "%-d %b %Y"))
  end

  def no_total_sentence(holdings)
    return t("holdings.index.sin_nada_hoy_nota") if holdings[:sold_out]
    return t("holdings.index.falta_cambio") if holdings[:unpriced].empty?

    t("holdings.index.falta_precio", names: holdings[:unpriced].map(&:name).to_sentence)
  end

  def dollar_sentence(dollar)
    t("holdings.index.dolar", antes: number_with_precision(dollar[:paid], precision: 2), hoy: number_with_precision(dollar[:today], precision: 2)) if dollar
  end

  def concentration_name(part)
    part.kind == :sector ? sector_label(part.name) : t("holdings.index.parte.#{part.kind}")
  end

  # Only a sector is something to lean on; a fund's inside is not known.
  def concentration_title(parts)
    top = parts.find { |part| part.kind == :sector }
    top && top.percent.round >= 40 ? t("holdings.index.recargado", percent: top.percent.round, sector: sector_label(top.name)) : t("holdings.index.repartido")
  end

  # In the asset's own currency: how the purchase did, without the dollar's part.
  def since_purchase(trade)
    now = trade.asset.current_price
    return t("today.sin_dato") unless now && trade.currency == trade.asset.currency

    "#{signed_whole((now - trade.price_per_share) / trade.price_per_share * 100)}%"
  end

  def trade_sentence(trade)
    t("holdings.index.movimiento", lado: t("positions.index.lado_#{trade.side}").upcase_first, fecha: l(trade.executed_at.to_date, format: "%-d %b %Y"),
                                   titulos: format_shares(trade.shares), price: plain_price(trade.price_per_share), currency: trade.currency)
  end

  def held_sentence(row)
    return t("today.sin_precio") if row.worth.nil?

    worth = "#{whole(row.worth)} #{row.asset.currency}"
    return worth if row.share.nil?

    t("holdings.index.vale_y_pesa", worth: worth, percent: row.share < 1 ? t("holdings.index.menos_de_uno").downcase_first : "#{row.share.round}%")
  end

  def over_time_sentence(points, currency)
    first, last = points.values_at(0, -1)
    added = last.contributed - first.value
    change = last.value - last.contributed
    t("holdings.index.desde_que_cuento", desde: l(first.date, format: "%-d de %B de %Y"), start: whole(first.value), hasta: l(last.date, format: "%-d de %B"), value: whole(last.value), currency: currency,
                                         movido: t("holdings.index.movido.#{standing(added)}", amount: whole(added.abs)), cambio: t("holdings.index.cambio_en_ese_tiempo.#{standing(change)}", amount: whole(change.abs)))
  end

  def rest_of_holdings(rows)
    gains = rows.filter_map(&:gain)
    t("holdings.index.ver_las_demas", count: rows.size, ganan: gains.count(&:positive?), pierden: gains.count(&:negative?))
  end

  def over_time_series(points)
    [ [ :contributed, "--color-border-strong" ], [ :value, "--color-fg-default" ] ].map do |line, token|
      { data: points.map { |point| { time: point.date.to_s, value: point.public_send(line) } }, token: token, width: 2, whole: true }
    end.to_json
  end

  # Nothing to say when nothing is in dollars, or a rate or a price is missing.
  def dollar_weight(exposure)
    return unless exposure && exposure.usd_value.positive?

    move = Trading::Domain::CurrencyExposure::MOVE_PERCENT
    t("holdings.index.peso_del_dolar", share: exposure.usd_share, move: move, effect: whole(exposure.effect_of(move)))
  end

  def sold_result(gain, currency) = gain ? past_gain(gain, currency) : t("holdings.index.sin_cambio_guardado")

  def followed_sentence(item)
    percent = followed_since_percent(item)
    percent ? t("holdings.index.desde_que_la_sigues", percent: "#{signed_whole(percent)}%") : item.asset.symbol
  end

  private

  def whole(amount) = number_with_delimiter(amount.round)

  def past_gain(gain, currency) = t("holdings.index.vendida.#{standing(gain)}", amount: whole(gain.abs), currency: currency)

  def standing(amount)
    return :igual if amount.round.zero?

    amount.negative? ? :perdiendo : :ganando
  end

  # Yahoo's names are translated; one the table does not know shows as given.
  def sector_label(sector)
    return t("comun.tipo_activo.#{sector}") if sector.is_a?(Symbol)

    t("comun.sector.#{sector.parameterize(separator: '_')}", default: sector)
  end
end
