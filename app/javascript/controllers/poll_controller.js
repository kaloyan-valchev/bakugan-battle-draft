import { Controller } from "@hotwired/stimulus"

// Reloads the page every few seconds while we wait for the other player's move.
export default class extends Controller {
  static values = { seconds: { type: Number, default: 5 } }

  connect() {
    this.timer = setTimeout(() => window.location.reload(), this.secondsValue * 1000)
  }

  disconnect() {
    clearTimeout(this.timer)
  }
}
