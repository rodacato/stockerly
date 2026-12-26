import { Controller } from "@hotwired/stimulus"

// Says which file was chosen, because the native input is visually hidden.
export default class extends Controller {
  static targets = ["name"]

  connect() {
    this.placeholder = this.nameTarget.textContent
  }

  show({ target }) {
    this.nameTarget.textContent = target.files[0]?.name || this.placeholder
  }
}
