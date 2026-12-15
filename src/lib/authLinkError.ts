import { ref } from 'vue'

// Supabase reports a failed e-mail link (expired, already used, …) by redirecting with
// `#error=…&error_code=…` (or `?error=…`). The hash router would read that as a page path, so we pick it
// up here, before the router starts, clean the URL and send the user to the login page.
// Imported by the router, so this runs before createRouter.

export const authLinkError = ref<string | null>(null) // Supabase error_code, e.g. "otp_expired"

function read(params: URLSearchParams) {
  return params.get('error') ? params.get('error_code') ?? params.get('error') : null
}

const hash = new URLSearchParams(window.location.hash.replace(/^#\/?/, ''))
const query = new URLSearchParams(window.location.search)
const code = read(hash) ?? read(query)

if (code) {
  authLinkError.value = code
  window.history.replaceState(window.history.state, '', `${window.location.pathname}#/login`)
}
