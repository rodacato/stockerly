module TradeImportsHelper
  def found_sentence(lines)
    buys, sells = lines.partition { |line| line.side == "buy" }.map(&:size)
    parts = { compras: buys, ventas: sells }.select { |_, count| count.positive? }.map { |kind, count| t("trade_imports.preview.#{kind}", count: count) }
    t("trade_imports.preview.encontre", que: parts.to_sentence)
  end

  def difference_sentence(difference)
    shares = { stated: plain_shares(difference.stated), recorded: plain_shares(difference.recorded) }
    difference.missing.positive? ? t("trade_imports.check.falta", **shares) : t("trade_imports.check.sobra", **shares)
  end

  def plain_shares(shares) = number_with_precision(shares, precision: 6, delimiter: ",", strip_insignificant_zeros: true)
end
