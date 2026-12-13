<script setup>
import { computed, ref, watch } from 'vue'
import { EyeInvisibleOutlined, EyeOutlined, LockOutlined, UserOutlined } from '@ant-design/icons-vue'
import storePhoto from '../assets/login-store.jpg'
import Icon from './Icon.vue'

defineProps({ busy: Boolean, error: String })
defineEmits(['submit', 'reset-preview'])

const username = defineModel('username', { type: String, required: true })
const password = defineModel('password', { type: String, required: true })
const credentials = computed(() => ({ username: username.value, password: password.value }))
const passwordVisible = ref(false)
const loginHelp = __DEMO__ ? {
  intro: '使用演示账号或已创建的员工账号登录。',
  title: '离线演示账号',
  account: { username: 'admin123', password: '123456' },
  note: '刷新页面后，演示数据会恢复初始状态。',
} : import.meta.env.MODE === 'preview' ? {
  intro: '离线预览 · 使用测试账号登录。',
  title: '陈店长测试账号',
  account: { username: 'admin123', password: '123456' },
  note: '刷新或重新打开会恢复初始样例。退出后在本页重新登录，可继续本次测试。样例会员手机号为 19900000001。',
  reset: true,
} : {
  intro: '使用门店分配的员工账号登录。',
  title: '登录帮助',
  details: '忘记密码或账号停用时，请联系店长。',
  note: '请使用初始化时创建的店长账号或已分配的员工账号。',
}

watch(password, value => {
  if (!value) passwordVisible.value = false
})
</script>

<template>
  <main class="signin-page">
    <div class="signin-shell">
      <header class="store-visual">
        <img :src="storePhoto" alt="" class="store-photo" />
        <div class="store-brand">
          <span class="store-icon"><Icon name="shop" /></span>
          <span>商店进销存管理系统</span>
        </div>
        <div class="store-caption">
          <p class="store-title">门店工作台</p>
          <p class="store-description">采购入库、柜台销售、库存管理</p>
        </div>
      </header>

      <section class="signin-panel" aria-labelledby="signin-title">
        <div class="signin-content">
          <h1 id="signin-title">员工登录</h1>
          <p class="signin-intro">{{ loginHelp.intro }}</p>

          <a-alert v-if="error" :message="error" type="error" show-icon class="signin-error" />
          <a-form
            :model="credentials"
            name="signin"
            layout="vertical"
            :required-mark="false"
            :aria-busy="busy"
            @finish="$emit('submit')"
          >
            <a-form-item label="登录名" name="username" :rules="[{ required: true, whitespace: true, message: '请输入登录名' }]">
              <a-input v-model:value="username" size="large" autocomplete="username" maxlength="64" :readonly="busy">
                <template #prefix><UserOutlined aria-hidden="true" /></template>
              </a-input>
            </a-form-item>
            <a-form-item label="密码" name="password" :rules="[{ required: true, message: '请输入密码' }]">
              <a-input
                v-model:value="password"
                :type="passwordVisible ? 'text' : 'password'"
                size="large"
                autocomplete="current-password"
                :readonly="busy"
              >
                <template #prefix><LockOutlined aria-hidden="true" /></template>
                <template #suffix>
                  <button
                    class="password-toggle"
                    type="button"
                    :aria-label="passwordVisible ? '隐藏密码' : '显示密码'"
                    @click="passwordVisible = !passwordVisible"
                  >
                    <EyeInvisibleOutlined v-if="passwordVisible" aria-hidden="true" />
                    <EyeOutlined v-else aria-hidden="true" />
                  </button>
                </template>
              </a-input>
            </a-form-item>
            <a-button class="signin-submit" type="primary" size="large" block html-type="submit" :loading="busy">登录</a-button>
          </a-form>

          <aside class="signin-help" aria-labelledby="signin-help-title">
            <h2 id="signin-help-title">{{ loginHelp.title }}</h2>
            <dl v-if="loginHelp.account">
              <div><dt>登录名</dt><dd><code>{{ loginHelp.account.username }}</code></dd></div>
              <div><dt>密码</dt><dd><code>{{ loginHelp.account.password }}</code></dd></div>
            </dl>
            <p v-else class="signin-help-details">{{ loginHelp.details }}</p>
            <p>{{ loginHelp.note }}</p>
            <a-button v-if="loginHelp.reset" type="link" :disabled="busy" @click="$emit('reset-preview')">恢复初始样例</a-button>
          </aside>
        </div>
      </section>
    </div>
  </main>
</template>

<style scoped>
.signin-page {
  display: grid;
  place-items: center;
  min-height: 100vh;
  min-height: 100dvh;
  padding: clamp(24px, 5vw, 72px);
  background: radial-gradient(ellipse at 10% 0%, #e7ede3, transparent 68%), #f6f5ef;
  color: #172d25;
}

.signin-shell {
  display: grid;
  grid-template-columns: minmax(0, 1.05fr) minmax(0, 1fr);
  width: min(100%, 1136px);
  min-height: 650px;
  border: 1px solid #dce5d9;
  border-radius: 26px;
  overflow: hidden;
  background: #fffefa;
  box-shadow: 0 24px 70px #1c392320, 0 3px 12px #1c392309;
}

.store-visual {
  position: relative;
  isolation: isolate;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  min-width: 0;
  padding: clamp(26px, 3.25vw, 48px);
  background: #14392c;
  color: #fffef6;
}

.store-photo,
.store-visual::after {
  position: absolute;
  inset: 0;
  width: 100%;
  height: 100%;
  z-index: -1;
}

.store-photo {
  object-fit: cover;
  object-position: 56% center;
}

.store-visual::after {
  content: '';
  background: linear-gradient(180deg, #102a21df 0%, #13362b25 30%, #12312615 48%, #102f23fa 100%);
}

.store-brand {
  display: flex;
  align-items: center;
  gap: 12px;
  font-size: .9375rem;
  font-weight: 650;
}

.store-icon {
  display: grid;
  place-items: center;
  flex: 0 0 42px;
  height: 42px;
  border: 1px solid #c7dccd55;
  border-radius: 12px;
  background: #e7f3e81f;
  color: #e2f1db;
  font-size: 1.25rem;
}

.store-caption { margin-block-end: 2px; }
.store-title { font-size: clamp(2.25rem, 4.1vw, 3.75rem); font-weight: 750; line-height: 1.16; }
.store-description { margin-top: 12px; color: #deebdf; font-size: 1rem; }

.signin-panel {
  display: grid;
  place-items: center;
  padding: clamp(36px, 4.7vw, 70px);
  min-width: 0;
}

.signin-content { width: min(100%, 366px); }
.signin-content h1 { font-size: clamp(1.875rem, 3vw, 2.625rem); font-weight: 750; line-height: 1.2; }
.signin-intro { color: #52665b; margin: 10px 0 30px; }
.signin-error { margin: 0 0 16px; }
.signin-content :deep(.ant-form-item) { margin-bottom: 19px; }
.signin-content :deep(.ant-form-item-label) { padding-bottom: 6px; }
.signin-content :deep(.ant-form-item-label > label) { color: #22382d; font-weight: 600; }

.signin-content :deep(.ant-input-affix-wrapper) {
  min-height: 48px;
  padding-inline: 13px;
  background: #fff;
}

.signin-content :deep(.ant-input-affix-wrapper:not(.ant-input-affix-wrapper-status-error)) { border-color: #cbd8cd; }
.signin-content :deep(.ant-input-prefix) { margin-inline-end: 10px; color: #577469; }
.signin-content :deep(.ant-input-affix-wrapper-focused:not(.ant-input-affix-wrapper-status-error)) { border-color: #237b62; box-shadow: 0 0 0 3px #237b6229; }

.password-toggle {
  display: grid;
  place-items: center;
  width: 32px;
  height: 32px;
  margin: -3px -5px -3px 2px;
  padding: 0;
  border: 0;
  border-radius: 6px;
  background: transparent;
  color: #496b5b;
  cursor: pointer;
}

.password-toggle:hover { color: #17543f; background: #edf4ec; }
.signin-submit.ant-btn-primary { height: 48px; border-color: #16563f; background: #16563f; font-weight: 650; }
.signin-submit.ant-btn-primary:not(:disabled):hover { border-color: #217454; background: #217454; }

.signin-help {
  margin-top: 24px;
  padding: 14px 16px;
  border: 1px solid #dbe6da;
  border-radius: 12px;
  background: #f1f5ee;
}

.signin-help h2 { color: #214c39; font-size: .875rem; font-weight: 700; }
.signin-help dl, .signin-help-details { margin: 7px 0; }
.signin-help dl { display: flex; flex-wrap: wrap; gap: 6px 22px; }
.signin-help dl > div { display: flex; align-items: baseline; gap: 7px; }
.signin-help dt, .signin-help p { color: #4d6456; font-size: .8125rem; }
.signin-help dd { margin: 0; }
.signin-help code { color: #193f30; font: 650 .875rem/1.4 Consolas, 'Courier New', monospace; }

@media (max-width: 760px) {
  .signin-page { padding: 22px 16px; }
  .signin-shell { grid-template-columns: minmax(0, 1fr); min-height: auto; max-width: 490px; border-radius: 20px; }
  .store-visual { padding: 19px 23px; }
  .store-photo, .store-visual::after, .store-caption { display: none; }
  .store-brand { gap: 10px; }
  .store-icon { flex-basis: 35px; height: 35px; border-radius: 9px; font-size: 1.0625rem; }
  .signin-panel { padding: 28px clamp(18px, 6vw, 38px); }
  .signin-intro { margin: 8px 0 22px; }
  .signin-help { margin-top: 20px; }
}

@media (max-width: 760px) and (max-height: 680px) {
  .signin-page { place-items: start center; padding-block: 12px; }
}
</style>
