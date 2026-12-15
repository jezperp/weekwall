// Invite links look like https://…/weekwall/?invite=<token>. The token is kept in localStorage so it survives
// sign-up, the e-mail confirmation link (which usually opens a new tab) and sign-in; it is accepted in phase 1.
// Imported by the router, so this runs before createRouter.

const STORAGE_KEY = 'weekwall:invite'

const query = new URLSearchParams(window.location.search)
const token = query.get('invite')

if (token) {
  localStorage.setItem(STORAGE_KEY, token)
  query.delete('invite')
  const search = query.toString()
  window.history.replaceState(
    window.history.state,
    '',
    `${window.location.pathname}${search ? `?${search}` : ''}${window.location.hash}`,
  )
}

export function pendingInvite(): string | null {
  return localStorage.getItem(STORAGE_KEY)
}

export function clearPendingInvite() {
  localStorage.removeItem(STORAGE_KEY)
}
