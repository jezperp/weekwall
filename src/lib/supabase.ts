import { ref } from 'vue'
import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL
const publishableKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY

// PKCE: e-mail links come back as `?code=…` instead of `#access_token=…`,
// which would clash with the hash router.
export const supabase = createClient(url, publishableKey, {
  auth: { flowType: 'pkce' },
})

// Set when the user arrives via a "reset password" e-mail link; the router then forces the
// "choose a new password" page. Registered right here (before the client finishes reading the URL)
// so the event can't be missed.
export const passwordRecovery = ref(false)
supabase.auth.onAuthStateChange((event) => {
  if (event === 'PASSWORD_RECOVERY') passwordRecovery.value = true
})
