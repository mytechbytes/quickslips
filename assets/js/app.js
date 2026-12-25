// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//
// If you have dependencies that try to import CSS, esbuild will generate a separate `app.css` file.
// To load it, simply add a second `<link>` to your `root.html.heex` file.

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/quickslips"
import topbar from "../vendor/topbar"
import "@tailwindplus/elements";
import {mountBillApp} from "./bill/main"
import {mountContactCheck} from "./contact"
import "./locale"
import {startTagManager, stopTagManager} from "./analytics"
import {mountConsent} from "./consent"

// Google Tag Manager (analytics). Only the live site loads it, so visits while building or testing are not counted.
// Every visitor is asked first (the banner of the root layout): it starts when they agree and stops when they take
// that back (consent.ts). The tags it runs are set in the Tag Manager account.
mountConsent({
  start: () => {
    if (process.env.NODE_ENV === "production") startTagManager("GTM-T9KX6WPW")
  },
  stop: stopTagManager,
})

// The "Keep QuickSlips free" bar at the top of every page can be closed; this browser remembers it. The state is on <html>,
// so it holds through the page changes of LiveView (CSS hides the bar: see app.css).
const SUPPORT_BAR_KEY = "quickslips-support-bar"
try {
  if (localStorage.getItem(SUPPORT_BAR_KEY) === "closed") document.documentElement.dataset.supportBar = "closed"
} catch {
  // no storage: the bar shows on every page
}
document.addEventListener("click", (event) => {
  if (!(event.target instanceof Element) || !event.target.closest("[data-close-support-bar]")) return
  document.documentElement.dataset.supportBar = "closed"
  try {
    localStorage.setItem(SUPPORT_BAR_KEY, "closed")
  } catch {
    // not remembered
  }
})

// The form and the preview of a bill's page (`TemplateLive`): started when the page is there, stopped when it goes.
const BillApp = {
  mounted() { this.stop = mountBillApp(this.el) },
  destroyed() { this.stop?.() },
}

// The contact form (`ContactLive`) is the web component of Pratham Desk: its script is added once, when the page
// that holds the form is there.
const PrathamForm = {
  mounted() {
    if (document.getElementById("pratham-embed")) return
    const script = document.createElement("script")
    script.id = "pratham-embed"
    script.src = "https://prathamdesk.mytechbytes.in/assets/js/embed.js"
    script.async = true
    document.head.appendChild(script)
  },
}

// The Turnstile check of the log-in and sign-up pages (`turnstile_check/1` in `QuickSlipsWeb.UI`): it tells the server each token
// it gets, and it also copies each token into the hidden inputs `data-fill` names, for the form that the browser
// sends (the log-in with a password) and not the LiveView.
const AuthTurnstile = {
  mounted() {
    const fill = this.el.dataset.fill
    this.check = mountContactCheck(this.el, token => {
      if (fill) document.querySelectorAll(fill).forEach(input => { input.value = token ?? "" })
      this.pushEvent("turnstile", {token})
    })
    this.handleEvent("turnstile:reset", () => this.check.reset())
  },
  destroyed() { this.check?.stop() },
}

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  // The locale of the page the visitor is on goes along when a LiveView connects (see `Plugs.Locale.on_mount/4`).
  params: () => ({_csrf_token: csrfToken, locale: document.documentElement.dataset.locale}),
  hooks: {...colocatedHooks, BillApp, PrathamForm, AuthTurnstile},
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#29d"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

// connect if there are any LiveViews on the page
liveSocket.connect()

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

// The lines below enable quality of life phoenix_live_reload
// development features:
//
//     1. stream server logs to the browser console
//     2. click on elements to jump to their definitions in your code editor
//
if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    // Enable server log streaming to client.
    // Disable with reloader.disableServerLogs()
    reloader.enableServerLogs()

    // Open configured PLUG_EDITOR at file:line of the clicked element's HEEx component
    //
    //   * click with "c" key pressed to open at caller location
    //   * click with "d" key pressed to open at function component definition location
    let keyDown
    window.addEventListener("keydown", e => keyDown = e.key)
    window.addEventListener("keyup", _e => keyDown = null)
    window.addEventListener("click", e => {
      if(keyDown === "c"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtCaller(e.target)
      } else if(keyDown === "d"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtDef(e.target)
      }
    }, true)

    window.liveReloader = reloader
  })
}
if ("serviceWorker" in navigator && process.env.NODE_ENV === "production") {
  navigator.serviceWorker.register("/sw.js").catch((error) => console.warn("sw failed", error))
}

