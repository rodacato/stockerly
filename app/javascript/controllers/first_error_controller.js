import { Controller } from "@hotwired/stimulus"

// Turbo scrolls to the top after showing a refused form, and the error stays below the fold.
export default class FirstErrorController extends Controller {
  connect() {
    this.timer = setTimeout(() => {
      this.element.focus({ preventScroll: true })
      this.element.scrollIntoView({ block: "center" })
    }, 100)
  }

  disconnect() {
    clearTimeout(this.timer)
  }
}
