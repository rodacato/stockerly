module DecisionsHelper
  # A crossed exit asks for an answer; buying more is not one, and waiting is offered once.
  def decision_forms(holding)
    pending = holding.exits.select(&:pending?)
    return %w[keep sell buy] if pending.empty? || holding.last&.agreed_sale?

    pending.any?(&:snoozed_until) ? %w[sell keep] : %w[sell wait keep]
  end

  def saved_decision(decision) = t("market.show.guardado.#{decision.kind}", **decision_size(decision))

  def written_sentence(decision)
    t("market.show.quisiste.#{decision.kind}", fecha: l(decision.created_at.to_date, format: "%-d %b"), **decision_size(decision))
  end

  def decision_size(decision)
    case decision.kind
    when "sell" then { part: t("market.show.partes.#{decision.part}").downcase_first }
    when "wait" then { hasta: l(decision.wait_until, format: "%-d de %B") }
    when "buy" then { amount: plain_price(decision.amount), currency: decision.asset.currency }
    else {}
    end
  end

  # In pesos too when the asset is not in pesos: the peso alone can turn a gain into a loss.
  def holding_result(holding, currency)
    return plain_gain(holding.gain, currency) if currency != "USD" || holding.gain.nil? || holding.gain_mxn.nil?

    result_sentence("USD" => holding.gain, "MXN" => holding.gain_mxn)
  end

  def open_sentence(item)
    case item.state
    when :to_sell then t("today.show.venta_titulo", name: item.asset.name, part: decision_size(item.decision)[:part])
    when :to_buy then t("decisions.index.quedaste_en_comprar", **decision_size(item.decision))
    when :in_words then item.decision.exit_note
    else t("today.sales", when: exit_condition(item.exit_price))
    end
  end

  def entry_sentence(decision)
    size = decision_size(decision)
    size[:condition] = exit_condition(decision) if decision.exit_price
    kind = decision.exit_price && (decision.keep? || decision.buy?) ? "#{decision.kind}_con_salida" : decision.kind
    t("decisions.index.hiciste.#{kind}", **size)
  end

  def growth_sentence(growth)
    return t("market.show.dato_falta") if growth.nil?

    percent = number_with_precision(growth.abs * 100, precision: 0)
    growth.negative? ? t("market.show.ventas_menos", percent: percent) : t("market.show.ventas_mas", percent: percent)
  end

  def multiple_sentence(multiple)
    return t("market.show.dato_falta") if multiple.nil?
    return t("market.show.sin_ganancias") unless multiple.positive?

    t("market.show.anos_de_ganancias", count: multiple.round)
  end

  # What reaching this exit would mean against what was paid.
  def exit_outcome(exit_price, holding)
    amount = (exit_price.price - holding.paid) * holding.shares
    t(amount.negative? ? "market.show.perderias" : "market.show.ganarias", amount: number_with_precision(amount.abs, precision: 0, delimiter: ","),
                                                                         currency: exit_price.asset.currency)
  end

  def decision_error(errors, field)
    message = errors&.dig(field)&.first
    return unless message

    params[field].blank? ? t("market.show.falta.#{field}") : t("market.show.error.#{field}", message: message)
  end
end
