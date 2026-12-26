import { Controller } from "@hotwired/stimulus"

export default class ClipboardController extends Controller {
  static values = { text: String }
  static targets = ["done", "failed"]

  async copy(event) {
    event.preventDefault()
    let copied = true
    try {
      await navigator.clipboard.writeText(this.textValue)
    } catch {
      copied = false
    }
    this.doneTargets.forEach((element) => { element.hidden = !copied })
    this.failedTargets.forEach((element) => { element.hidden = copied })
  }
}
