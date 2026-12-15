<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import { ref } from 'vue'
import { useRouter } from 'vue-router'
import { useAuthStore } from '@/stores/auth'
import { authLinkError } from '@/lib/authLinkError'
import { pendingInvite } from '@/lib/invite'

const { t } = useI18n()
const auth = useAuthStore()
const router = useRouter()
const email = ref('')
const password = ref('')
const mode = ref<'signin' | 'signup' | 'forgot'>('signin')
const error = ref('')
const info = ref('')
const loading = ref(false)

// Opened via an invite link: most invitees don't have an account yet, so start on sign-up.
const invited = !!pendingInvite()
if (invited) mode.value = 'signup'

// Arrived via an e-mail link that failed (expired or already used): explain and offer a new link.
if (authLinkError.value) {
  error.value = authLinkError.value === 'otp_expired' ? t('login.linkExpired') : t('login.linkError')
  mode.value = 'forgot'
  authLinkError.value = null
}

function switchMode(next: 'signin' | 'signup' | 'forgot') {
  mode.value = next
  error.value = ''
  info.value = ''
}

async function submit() {
  error.value = ''
  info.value = ''
  loading.value = true
  try {
    if (mode.value === 'signin') {
      await auth.signIn(email.value, password.value)
      router.push({ name: 'home' })
    } else if (mode.value === 'forgot') {
      await auth.requestPasswordReset(email.value)
      info.value = t('login.resetSent')
    } else {
      await auth.signUp(email.value, password.value)
      info.value = t('login.checkEmail')
      mode.value = 'signin'
    }
  } catch (e) {
    error.value = e instanceof Error ? e.message : t('common.somethingWrong')
  } finally {
    loading.value = false
  }
}
</script>

<template>
  <main class="login">
    <form class="login__card card" @submit.prevent="submit">
      <h1 class="login__title">WeekWall</h1>
      <p v-if="invited" class="text-muted text-center">{{ t('login.invited') }}</p>

      <div class="mb-3">
        <label class="form-label" for="email">{{ t('login.email') }}</label>
        <input id="email" v-model="email" type="email" class="form-control" required autocomplete="email" />
      </div>
      <div v-if="mode !== 'forgot'" class="mb-3">
        <label class="form-label" for="password">{{ t('login.password') }}</label>
        <input id="password" v-model="password" type="password" class="form-control" required minlength="6"
          :autocomplete="mode === 'signin' ? 'current-password' : 'new-password'" />
      </div>
      <p v-else class="text-muted">{{ t('login.forgotHint') }}</p>

      <p v-if="error" class="text-danger">{{ error }}</p>
      <p v-if="info" class="text-success">{{ info }}</p>

      <button class="btn btn-primary w-100" type="submit" :disabled="loading">
        {{ mode === 'signin' ? t('login.signIn') : mode === 'forgot' ? t('login.sendReset') : t('login.signUp') }}
      </button>
      <template v-if="mode === 'signin'">
        <button class="btn btn-link w-100 mt-2" type="button" @click="switchMode('forgot')">
          {{ t('login.forgot') }}
        </button>
        <button class="btn btn-link w-100" type="button" @click="switchMode('signup')">{{ t('login.noAccount') }}</button>
      </template>
      <button v-else class="btn btn-link w-100 mt-2" type="button" @click="switchMode('signin')">
        {{ t('login.backToSignIn') }}
      </button>
    </form>
  </main>
</template>
