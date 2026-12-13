<script setup>
import { computed, reactive, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import zhCN from 'ant-design-vue/es/locale/zh_CN'
import Icon from './components/Icon.vue'
import LoginPage from './components/LoginPage.vue'
import { demo, prepareSession, preview, request, user } from './api.js'
import { can, home, nav, roleNames, today } from './model.js'

const route = useRoute()
const router = useRouter()
const mobile = ref(false)
const busy = ref(false)
const error = ref('')
const login = reactive({ username: '', password: '' })
const groups = computed(() => nav.map(group => ({
  ...group,
  links: group.links.filter(link => (demo || !link.demoOnly) && can(user.value, ...link.roles)),
})).filter(group => group.links.length))
const currentGroup = computed(() => groups.value.find(group => group.links.some(link => link.path === route.path)))
const primaryColor = '#19583f'
const theme = { token: { colorPrimary: primaryColor, colorInfo: primaryColor, borderRadius: 8, fontFamily: 'inherit', colorText: '#203638', colorBorder: '#d8e3e1' }, components: { Table: { headerBg: '#f3f7f6', headerColor: '#435a5a' } } }

watch(() => route.fullPath, () => { mobile.value = false })

async function signIn() {
  if (busy.value) return
  busy.value = true
  error.value = ''
  try {
    if (!demo) await prepareSession()
    const session = await request('/auth/login', {
      method: 'POST', body: { username: login.username.trim(), password: login.password },
    })
    user.value = session.user
    await router.replace(home[session.user.role])
  } catch (cause) { error.value = cause.message } finally {
    login.password = ''
    busy.value = false
  }
}

async function signOut() {
  if (busy.value) return
  busy.value = true
  error.value = ''
  try {
    await request('/auth/logout', { method: 'POST' })
    user.value = null
    await router.replace('/login')
  } catch (cause) { error.value = cause.message } finally { busy.value = false }
}

function resetPreview() {
  if (!busy.value && window.confirm('恢复初始样例会清除本次预览的操作。确定恢复吗？')) window.location.reload()
}
</script>

<template>
  <a-config-provider :locale="zhCN" :theme="theme">
    <LoginPage
      v-if="!user"
      v-model:username="login.username"
      v-model:password="login.password"
      :busy="busy"
      :error="error"
      @submit="signIn"
      @reset-preview="resetPreview"
    />
    <div v-else class="workspace">
      <a class="skip-link" href="#main-content" @click.prevent="($event.currentTarget.ownerDocument.getElementById('main-content'))?.focus()">跳至主内容</a>
      <button v-if="mobile" class="scrim" type="button" aria-label="关闭导航" @click="mobile = false"></button>
      <aside class="sidebar" :class="{ 'is-open': mobile }">
        <RouterLink :to="home[user.role]" class="brand"><span class="brand-icon"><Icon name="shop" /></span><span>商店进销存<small>门店工作台</small></span></RouterLink>
        <nav aria-label="主导航">
          <section v-for="group in groups" :key="group.title" class="nav-group">
            <p>{{ group.title }}</p>
            <RouterLink v-for="link in group.links" :key="link.path" :to="link.path" class="nav-link" exact-active-class="is-active"><Icon :name="link.icon" /><span>{{ link.title }}</span></RouterLink>
          </section>
        </nav>
        <div class="sidebar-note"><i aria-hidden="true"></i>{{ demo ? '离线演示' : preview ? '测试环境' : '正式模式' }}</div>
      </aside>
      <div class="workspace-main">
        <header class="topbar">
          <div class="topbar-title">
            <button class="nav-toggle" type="button" aria-label="打开导航" :aria-expanded="mobile" @click="mobile = !mobile"><Icon name="menu" /></button>
            <span v-if="currentGroup" class="topbar-group">{{ currentGroup.title }}</span>
            <span>{{ route.meta.title }}</span>
          </div>
          <div class="topbar-tools"><span class="store-date"><Icon name="calendar" /> {{ today() }}</span><span class="avatar" aria-hidden="true">{{ user.employee_name?.slice(0, 1) }}</span><span class="user-label"><strong>{{ user.employee_name }}</strong><small>{{ roleNames[user.role] }}</small></span><a-button type="text" :loading="busy" @click="signOut"><Icon name="exit" />退出</a-button></div>
        </header>
        <div v-if="preview" class="preview-mobile-note">测试环境</div>
        <main id="main-content" class="content" tabindex="-1">
          <a-alert v-if="error" :message="error" type="error" show-icon class="spaced" />
          <RouterView />
        </main>
      </div>
    </div>
  </a-config-provider>
</template>

<style scoped>
.preview-mobile-note { display: none; }
@media (max-width: 730px) {
  .preview-mobile-note { display: block; background: #e7efe5; color: #254d39; padding: 4px 16px; font-size: .8rem; }
}
</style>
