module SavingsHelper
  KNOWN_ISSUERS = %w[CETES UDIBONO BONDDIA].freeze

  def pesos(amount) = "#{number_with_precision(amount, precision: 0, delimiter: ",")} MXN"

  def maturity_amount(maturity) = maturity.exact ? pesos(maturity.amount) : t("savings.show.cerca_de", amount: pesos(maturity.amount))

  def issuer_note(issuer) = KNOWN_ISSUERS.include?(issuer) ? t("savings.show.que_es.#{issuer.downcase}") : t("savings.show.que_es.otro")

  # What the month did, apart from what he moved.
  def month_sentence(month)
    size = { mes: l(month.period_end, format: "%B"), amount: pesos(month.earned.abs) }
    month.earned.negative? ? t("savings.show.perdio", **size) : t("savings.show.gano", **size)
  end
end
