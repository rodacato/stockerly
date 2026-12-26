module HoldingsHelper
  def signed_whole(amount)
    rounded = amount.round
    "#{"−" if rounded.negative?}#{"+" if rounded.positive?}#{number_with_delimiter(rounded.abs)}"
  end

  def standing_title(outcome) = t("holdings.index.van.#{standing(outcome.usd)}")

  def worth_sentence(totals)
    percent = totals[:cost].positive? ? totals[:outcome].usd / totals[:cost] * 100 : 0
    t("holdings.index.costo_y_valor", cost: number_with_delimiter(totals[:cost].round), worth: number_with_delimiter(totals[:worth].round),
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

  def since_purchase(percent) = percent.nil? ? t("today.sin_dato") : "#{signed_whole(percent)}%"

  private

  def standing(amount)
    return :igual if amount.round.zero?

    amount.negative? ? :perdiendo : :ganando
  end
end
