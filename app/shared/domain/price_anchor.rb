# What the current price is read against: your average cost when you hold the asset.
class PriceAnchor
  Reading = Data.define(:reference, :percent)

  def self.against_cost(price:, cost:)
    return nil if price.blank? || cost.blank?

    cost = cost.to_d
    return nil if cost.zero?

    Reading.new(reference: cost, percent: ((price.to_d - cost) / cost * 100).round(1))
  end
end
