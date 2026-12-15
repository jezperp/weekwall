<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import { useRouter } from 'vue-router'
import { useAuthStore } from '@/stores/auth'

// Placeholder home for phase 0: proves the login → guard → session chain. Replaced by the Overview in phase 2.
const { t } = useI18n()
const auth = useAuthStore()
const router = useRouter()

async function signOut() {
  await auth.signOut()
  router.replace({ name: 'login' })
}
</script>

<template>
  <main class="home container">
    <h1>{{ t('home.hello', { email: auth.session?.user.email ?? '' }) }}</h1>
    <p class="lead text-muted">{{ t('home.comingSoon') }}</p>
    <button class="btn btn-outline-secondary" type="button" @click="signOut">{{ t('home.signOut') }}</button>
  </main>
</template>
