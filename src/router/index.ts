import { createRouter, createWebHashHistory } from 'vue-router'
import { useAuthStore } from '@/stores/auth'
import { passwordRecovery } from '@/lib/supabase'
import '@/lib/authLinkError' // must run before the router reads the URL
import '@/lib/invite' // keeps ?invite=<token> through sign-up

// Hash history avoids 404 on reload when hosted on GitHub Pages.
const router = createRouter({
  history: createWebHashHistory(import.meta.env.BASE_URL),
  // New page/tab: start at the top. Back/forward: restore where the user was.
  scrollBehavior: (_to, _from, saved) => saved ?? { top: 0 },
  routes: [
    { path: '/', name: 'home', component: () => import('@/views/HomeView.vue'), meta: { requiresAuth: true } },
    // Choose a new password: after a reset link, or "Change password" in Settings.
    { path: '/password', name: 'password', component: () => import('@/views/PasswordView.vue'), meta: { requiresAuth: true } },
    { path: '/login', name: 'login', component: () => import('@/views/LoginView.vue') },
    // Unknown address: go home instead of showing an empty page.
    { path: '/:pathMatch(.*)*', redirect: { name: 'home' } },
  ],
})

router.beforeEach(async (to) => {
  const auth = useAuthStore()
  if (!auth.ready) await auth.init()
  if (to.meta.requiresAuth && !auth.isAuthenticated) return { name: 'login' }
  // Came in via a reset link: set a new password before anything else.
  if (passwordRecovery.value && auth.isAuthenticated && to.name !== 'password') return { name: 'password' }
  if (to.name === 'login' && auth.isAuthenticated) return { name: 'home' }
})

export default router
