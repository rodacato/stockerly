module TradeImportsHelper
  def found_sentence(lines)
    buys, sells = lines.partition { |line| line.side == "buy" }.map(&:size)
    parts = { compras: buys, ventas: sells }.select { |_, count| count.positive? }.map { |kind, count| t("trade_imports.preview.#{kind}", count: count) }
    t("trade_imports.preview.encontre", que: parts.to_sentence)
  end

  def imported_sentence(report)
    added, corrected = report.values_at(:imported, :corrected)
    return t("trade_imports.create.nada") if added.zero? && corrected.zero?

    [ (t("trade_imports.create.corregi", count: corrected) if corrected.positive?), (t("trade_imports.create.listo", count: added) if added.positive?) ].compact.join(" ")
  end

  # What is surely the same comes answered; another price or quantity is his to say.
  def answered?(line, answer)
    given = choices[line.key]
    given ? given == answer : answer == "mine" && line.answers.exclude?("file")
  end

  def difference_sentence(difference)
    shares = { stated: plain_shares(difference.stated), recorded: plain_shares(difference.recorded) }
    difference.missing.positive? ? t("trade_imports.check.falta", **shares) : t("trade_imports.check.sobra", **shares)
  end

  # Columns keep the name they have in his file.
  def refused_row(detail)
    errors = detail[:errors].map { |column, messages| "#{column} #{messages.to_sentence}" }
    t("trade_imports.preview.rechazo.fila", numero: detail[:row], errores: errors.join("; "))
  end

  # Two prices he has to tell apart, however cheap the asset.
  def exact_price(price) = number_with_precision(price, precision: 8, delimiter: ",", strip_insignificant_zeros: true)

  def plain_shares(shares) = number_with_precision(shares, precision: 6, delimiter: ",", strip_insignificant_zeros: true)
end
