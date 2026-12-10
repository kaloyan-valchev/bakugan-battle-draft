import { Controller } from "@hotwired/stimulus"

// Waits for the other player. Every few seconds it asks a tiny status URL whether anything has
// changed, and only reloads the page if it has (so the page isn't rebuilt over and over).
export default class extends Controller {
  static values = { url: String, token: String, seconds: { type: Number, default: 3 } }

  connect() {
    this.stopped = false
    this.schedule()
  }

  disconnect() {
    this.stopped = true
    clearTimeout(this.timer)
  }

  schedule() {
    this.timer = setTimeout(() => this.check(), this.secondsValue * 1000)
  }

  async check() {
    try {
      const response = await fetch(this.urlValue, { headers: { Accept: "application/json" }, credentials: "same-origin" })
      if (response.ok) {
        const data = await response.json()
        if (data.token !== this.tokenValue) {
          window.location.reload()
          return
        }
      }
    } catch (error) {
      // Offline for a moment: just try again.
    }
    if (!this.stopped) this.schedule()
  }
}
