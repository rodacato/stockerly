module SavingsHelper
  KNOWN_ISSUERS = %w[CETES UDIBONO BONDDIA].freeze

  def pesos(amount) = "#{number_with_precision(amount, precision: 0, delimiter: ",")} MXN"

  def maturity_amount(maturity) = maturity.exact ? pesos(maturity.amount) : t("savings.show.cerca_de", amount: pesos(maturity.amount))

  def maturity_notes(maturities, month)
    [ (t("savings.show.pagan_cetes") if maturities.any?(&:exact)),
      (t("savings.show.valian_otros", fecha: l(month.period_end, format: "%-d de %B")) unless maturities.all?(&:exact)) ].compact
  end

  def issuer_note(issuer) = KNOWN_ISSUERS.include?(issuer) ? t("savings.show.que_es.#{issuer.downcase}") : t("savings.show.que_es.otro")

  def rhythm_name(purchase)
    purchase.weekday ? t("savings.show.cada_semana", dia: t("date.day_names")[purchase.weekday]) : t("savings.show.cada_mes", dia: purchase.month_day)
  end

  def charge_answer(charge)
    fecha = l(charge.due_on, format: "%-d de %B")
    charge.happened? ? t("savings.show.dijiste_si", fecha: fecha) : t("savings.show.dijiste_no", fecha: fecha)
  end

  def rhythm_options
    { t("savings.show.por_semana") => (1..5).map { |day| [ t("savings.show.cada_semana", dia: t("date.day_names")[day]), "w#{day}" ] },
      t("savings.show.por_mes") => (1..31).map { |day| [ t("savings.show.cada_mes", dia: day), "m#{day}" ] } }
  end

  def yearly(rate) = "#{number_with_precision(rate, precision: 1)}%"

  def inflation_sentences(reading)
    linked = t("savings.show.sobre_inflacion", rate: yearly(reading.over)) if reading.over
    return [ (t("savings.show.sin_inflacion", issuers: reading.issuers.to_sentence) if reading.rate), linked ].compact unless reading.inflation && reading.rate

    size = { issuers: reading.issuers.to_sentence, rate: yearly(reading.rate), inflation: yearly(reading.inflation), mes: l(reading.month, format: "%B") }
    [ reading.ahead? ? t("savings.show.le_gana", **size) : t("savings.show.no_le_gana", **size), linked ].compact
  end

  # What the month did, apart from what he moved.
  def month_sentence(month)
    size = { mes: l(month.period_end, format: "%B"), amount: pesos(month.earned.abs) }
    month.earned.negative? ? t("savings.show.perdio", **size) : t("savings.show.gano", **size)
  end
end
