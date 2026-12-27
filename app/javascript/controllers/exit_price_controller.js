import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "output"]
  static values = { current: Number, kept: Number, paid: Number, shares: Number, loses: String, wins: String, today: String }

  connect() { this.show() }
  disconnect() { clearTimeout(this.timer) }

  queue() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.show(), 500)
  }

  show() {
    const price = this.parse(this.inputTarget.value)
    this.outputTarget.textContent = price > 0 ? this.sentence(price) : ""
  }

  sentence(price) {
    // One kept from before the price moved is still accepted, even if it is now today's.
    if (price === this.currentValue && price !== this.keptValue) return this.todayValue

    const amount = (price - this.paidValue) * this.sharesValue
    const template = amount < 0 ? this.losesValue : this.winsValue
    return template.replace("{amount}", Math.abs(amount).toLocaleString("en-US", { maximumFractionDigits: 0 }))
  }

  // Same reading as Trading::Domain::TypedPrice: "90,5" is ninety and a half.
  parse(text) {
    const typed = text.replace(/usd|mxn|\$|\s/gi, "")
    const grouped = /^[1-9]\d{0,2}(,\d{3})+(\.\d+)?$/.test(typed)
    return Number(grouped ? typed.replace(/,/g, "") : typed.replace(",", "."))
  }
}
