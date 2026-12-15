<script setup lang="ts">
import { useI18n } from 'vue-i18n'
import { ref } from 'vue'
import { useRouter } from 'vue-router'
import { useAuthStore } from '@/stores/auth'
import { passwordRecovery } from '@/lib/supabase'

const { t } = useI18n()
const auth = useAuthStore()
const router = useRouter()

const password = ref('')
const repeat = ref('')
const error = ref('')
const done = ref(false)
const loading = ref(false)

async function submit() {
  error.value = ''
  if (password.value !== repeat.value) {
    error.value = t('password.mismatch')
    return
  }
  loading.value = true
  try {
    await auth.updatePassword(password.value)
    passwordRecovery.value = false
    done.value = true
  } catch (e) {
    error.value = e instanceof Error ? e.message : t('common.somethingWrong')
  } finally {
    loading.value = false
  }
}

function leave() {
  passwordRecovery.value = false
  if (window.history.state?.back) router.back()
  else router.replace({ name: 'home' })
}
</script>

<template>
  <main class="login">
    <form class="login__card card" @submit.prevent="submit">
      <h1 class="login__title h2">{{ t('password.title') }}</h1>

      <template v-if="done">
        <p class="text-success">{{ t('password.changed') }}</p>
        <button class="btn btn-primary w-100" type="button" @click="router.replace({ name: 'home' })">
          {{ t('password.continue') }}
        </button>
      </template>

      <template v-else>
        <!-- Hidden username field helps password managers save the new password for the right account. -->
        <input type="email" class="d-none" autocomplete="username" :value="auth.session?.user.email ?? ''" readonly />
        <div class="mb-3">
          <label class="form-label" for="new-password">{{ t('password.new') }}</label>
          <input id="new-password" v-model="password" type="password" class="form-control" required minlength="6"
            autocomplete="new-password" />
        </div>
        <div class="mb-3">
          <label class="form-label" for="repeat-password">{{ t('password.repeat') }}</label>
          <input id="repeat-password" v-model="repeat" type="password" class="form-control" required minlength="6"
            autocomplete="new-password" />
        </div>

        <p v-if="error" class="text-danger">{{ error }}</p>

        <button class="btn btn-primary w-100" type="submit" :disabled="loading">{{ t('password.save') }}</button>
        <button class="btn btn-link w-100 mt-2" type="button" @click="leave">{{ t('common.cancel') }}</button>
      </template>
    </form>
  </main>
</template>
