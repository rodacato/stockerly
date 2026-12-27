module DecisionsHelper
  # The price on this page and, when a sent form is shown again, the one its exit was typed against.
  def seen_price_fields(asset, typed, error, name: ->(field) { field })
    typed = typed.symbolize_keys
    fields = { seen_price: asset.current_price }
    kept = kept_exit(typed[:exit_price], error)
    fields.update(kept_exit: kept, kept_price: Trading::Domain::SeenPrice.parse(typed, asset)) if kept
    safe_join(fields.map { |field, value| hidden_field_tag(name.(field), value, id: nil) })
  end

  def kept_exit(text, error) = (text.presence if request.post? && error.blank?)

  # A crossed exit asks for an answer; buying more is not one, and waiting is offered once.
  def decision_forms(holding)
    pending = holding.exits.select(&:pending?)
    return %w[keep sell buy] if pending.empty? || holding.last&.agreed_sale?

    pending.any?(&:snoozed_until) ? %w[sell keep] : %w[sell wait keep]
  end

  def asset_way_back
    case params[:from]
    when "compras" then [ t("market.show.regresar_a.compras"), holdings_path(lista: 1, anchor: "compras") ]
    when "decisiones" then [ t("market.show.regresar_a.decisiones"), decisions_path ]
    else [ t("market.show.regresar_a.hoy"), dashboard_path ]
    end
  end

  def saved_decision(decision) = t("market.show.guardado.#{decision.kind}", **decision_size(decision))

  def written_sentence(decision)
    t("market.show.quisiste.#{decision.kind}", fecha: l(LocalDay.of(decision.created_at), format: "%-d %b"), **decision_size(decision))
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
    holding.outcome ? outcome_sentence(holding.outcome) : plain_gain(holding.gain, currency)
  end

  def agreed_sentence(decision)
    size = decision_size(decision).merge(name: decision.asset.name)
    decision.sell? ? t("today.show.venta_titulo", **size) : t("decisions.index.quedaste_en_comprar", **size)
  end

  def open_sentence(item)
    case item.state
    when :to_sell, :to_buy then agreed_sentence(item.decision)
    when :in_words then item.decision.exit_note
    else t("today.sales", when: exit_condition(item.exit_price))
    end
  end

  def result_rows(decision, result)
    names = decision.sell? ? [ t("decisions.show.si_te_quedabas"), t("decisions.show.si_iba_al_indice") ] : [ decision.asset.name, t("holdings.index.lugar.index") ]
    names.zip([ result.asset_worth, result.index_worth ])
  end

  def entry_sentence(decision)
    size = decision_size(decision)
    size[:condition] = exit_condition(decision) if decision.exit_price
    kind = decision.exit_price && (decision.keep? || decision.buy?) ? "#{decision.kind}_con_salida" : decision.kind
    t("decisions.index.#{decision.settled_at ? "hecho_de_verdad" : "hiciste"}.#{kind}", **size)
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

  # What selling this part would mean today, or nothing over a missing price.
  def part_note(holding, asset, part)
    shares = holding.shares * Decision::PARTS.fetch(part).to_d
    value = shares * asset.current_price
    gain = value - (shares * holding.paid)
    t("market.show.parte_detalle", shares: format_shares(shares), symbol: asset.symbol, value: number_with_precision(value, precision: 0, delimiter: ","), currency: asset.currency,
                                   outcome: plain_gain(gain, asset.currency).downcase_first)
  end

  def waiting_note(holding, asset, worst_fall)
    return t("market.show.esperar_sin_dato") unless worst_fall

    lost = holding.shares * asset.current_price * worst_fall / 100
    t("market.show.esperar_costo", percent: worst_fall.round, amount: number_with_precision(lost, precision: 0, delimiter: ","), currency: asset.currency)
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
