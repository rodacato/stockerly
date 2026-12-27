import { Controller } from "@hotwired/stimulus"

// The trade sheet's live parts (D11): the running total, the FX rate for the
// date the movement actually happened rather than for today, and what the buy
// would do to an average cost you already hold.
export default class TradeSheetController extends Controller {
  static targets = ["date", "currency", "shares", "price", "fee", "fxRate", "fxCard", "fxLabel", "fxNote", "total", "projection", "symbol", "side", "maturityField", "maturity"]
  static values = {
    fxUrl: String, preferredCurrency: String, referenceCurrency: String,
    heldShares: Number, heldAvgCost: Number, heldSymbol: String, heldCurrency: String, lastSplitOn: String,
    fixedIncomeSymbols: Array
  }

  connect() {
    this.displayDivisor = null
    this.toggleMaturity()
    this.refreshRate()
  }

  symbolChanged() {
    this.toggleMaturity()
    this.recalculate()
  }

  // The figures typed for such a day are in other shares than the ones held.
  // A year still being typed reads as 0002 or 0202.
  get beforeSplit() {
    return this.dateTarget.value > "1000" && this.dateTarget.value < this.lastSplitOnValue
  }

  dateChanged() {
    // The shares the sheet came filled with are today's.
    const { value, defaultValue } = this.sharesTarget
    if (this.beforeSplit && value === defaultValue) this.sharesTarget.value = ""
    if (!this.beforeSplit && value === "") this.sharesTarget.value = defaultValue
    this.refreshRate()
  }

  sideChanged() {
    this.toggleMaturity()
    this.recalculate()
  }

  // A fixed-income buy opens its own lot, and a lot needs the date it matures.
  // Disabled while hidden so a stock never submits or requires it.
  toggleMaturity() {
    const symbol = this.symbolTarget.value.trim().toUpperCase()
    const needed = this.side === "buy" && this.fixedIncomeSymbolsValue.includes(symbol)
    this.maturityFieldTarget.hidden = !needed
    this.maturityTarget.disabled = !needed
  }

  get side() {
    return this.sideTargets.find(radio => radio.checked)?.value
  }

  async refreshRate() {
    // The card shows whenever there is a rate to capture — the trade stores its
    // currency against the reference, not against what the user reads in.
    const currency = this.currencyTarget.value
    const captured = currency && currency !== this.referenceCurrencyValue
    this.displayDivisor = null
    this.fxCardTarget.hidden = !captured
    if (captured) this.fxLabelTarget.textContent = this.label(currency)
    else this.fxRateTarget.value = ""
    this.recalculate()
    if (!currency || (!captured && currency === this.preferredCurrencyValue)) return

    const params = new URLSearchParams({ currency, date: this.dateTarget.value })
    try {
      const response = await fetch(`${this.fxUrlValue}?${params}`, { headers: { Accept: "application/json" } })
      const data = await response.json()
      if (currency !== this.currencyTarget.value) return
      this.displayDivisor = data.display_divisor
      if (captured) this.applyRate(data)
    } catch {
      // A failed lookup must not block entry: the field stays editable and the
      // note says so, rather than leaving a silent empty box.
      this.fxNoteTarget.textContent = this.fxNoteTarget.dataset.manual
    }
    this.recalculate()
  }

  applyRate({ rate, date_label: dateLabel }) {
    if (rate) {
      this.fxRateTarget.value = rate
      this.fxNoteTarget.textContent = this.fxNoteTarget.dataset.banxico.replace("%{date}", dateLabel)
    } else {
      this.fxRateTarget.value = ""
      this.fxNoteTarget.textContent = this.fxNoteTarget.dataset.manual
    }
  }

  recalculate() {
    const shares = parseFloat(this.sharesTarget.value)
    const price = parseFloat(this.priceTarget.value)
    this.project(shares, price)

    if (!shares || !price) {
      this.totalTarget.textContent = "—"
      return
    }

    const fee = parseFloat(this.feeTarget.value) || 0
    const rate = this.displayRate
    const currency = rate ? this.preferredCurrencyValue : this.currencyTarget.value
    this.totalTarget.textContent = `${currency} ${this.money((shares * price + fee) * (rate || 1))}`
  }

  // From the trade's currency to the preferred one, through the reference; null when a rate is missing.
  get displayRate() {
    const currency = this.currencyTarget.value
    if (!currency || currency === this.preferredCurrencyValue) return 1

    const fx = currency === this.referenceCurrencyValue ? 1 : parseFloat(this.fxRateTarget.value)
    const divisor = this.preferredCurrencyValue === this.referenceCurrencyValue ? 1 : this.displayDivisor
    return fx && divisor ? fx / divisor : null
  }

  // Where this buy leaves the average of a position already held. Stated in the
  // asset's own currency and only when the sheet is entering that currency —
  // averaging a price against a cost basis denominated differently would be
  // adding two units. The fee is deliberately out: it is a cost of the trade,
  // not part of what a share cost.
  project(shares, price) {
    if (!this.hasProjectionTarget) return

    const held = this.heldSharesValue
    const avg = this.heldAvgCostValue
    const symbol = (this.hasSymbolTarget ? this.symbolTarget.value : "").trim().toUpperCase()
    const usable = this.side === "buy" && held > 0 && avg > 0 &&
      symbol === this.heldSymbolValue &&
      this.currencyTarget.value === this.heldCurrencyValue &&
      !this.beforeSplit &&
      shares > 0 && price > 0

    if (!usable) {
      this.projectionTarget.hidden = true
      return
    }

    const projected = (held * avg + shares * price) / (held + shares)
    this.projectionTarget.hidden = false
    this.projectionTarget.textContent = this.projectionTarget.dataset.template
      .replace(/%\{currency\}/g, this.heldCurrencyValue)
      .replace("%{actual}", this.money(avg))
      .replace("%{proyectado}", this.money(projected))
  }

  money(value) {
    return value.toLocaleString("es-MX", { minimumFractionDigits: 2, maximumFractionDigits: 2 })
  }

  label(currency) {
    return this.fxLabelTarget.dataset.template
      .replace("%{base}", currency)
      .replace("%{target}", this.referenceCurrencyValue)
  }
}
