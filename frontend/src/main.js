import { createApp } from 'vue'
import { createRouter, createWebHashHistory } from 'vue-router'
import {
  Alert, Button, ConfigProvider, Empty, Form, Input, InputNumber, Modal, Pagination, Select, Spin, Switch, Table, Tabs, Tag,
} from 'ant-design-vue'
import 'ant-design-vue/dist/reset.css'
import App from './App.vue'
import Overview from './pages/Overview.vue'
import Records from './pages/Records.vue'
import Purchases from './pages/Purchases.vue'
import SaleNew from './pages/SaleNew.vue'
import Sales from './pages/Sales.vue'
import Inventory from './pages/Inventory.vue'
import Reports from './pages/Reports.vue'
import Accounts from './pages/Accounts.vue'
import Operations from './pages/Operations.vue'
import { nav, home } from './model.js'
import { demo, prepareSession, preview, user } from './api.js'
import './style.css'
import './workspace-theme.css'

const pages = [Overview, SaleNew, Sales, Purchases, Records, Inventory, Reports, Accounts, Operations]
const EmptyPage = { render: () => null }
const router = createRouter({
  history: createWebHashHistory(),
  routes: [
    { path: '/login', component: EmptyPage },
    ...nav.flatMap(group => group.links)
      .map((link, index) => ({ path: link.path, component: pages[index], meta: link }))
      .filter(route => demo || !route.meta.demoOnly),
    { path: '/:pathMatch(.*)*', redirect: '/login' },
  ],
})

let loaded = false
router.beforeEach(async to => {
  if (!loaded) {
    loaded = true
    try { user.value = (await prepareSession()).user } catch { /* The login page can retry initialization. */ }
  }
  if (to.path === '/login') return user.value ? home[user.value.role] : true
  if (!user.value) return '/login'
  if (!to.meta.roles?.includes(user.value.role)) return home[user.value.role]
  return true
})
window.addEventListener('session-expired', () => {
  user.value = null
  router.replace('/login')
})
if (preview) {
  window.addEventListener('pageshow', event => {
    if (event.persisted) window.location.reload()
  })
}

const app = createApp(App)
for (const component of [Alert, Button, ConfigProvider, Empty, Form, Input, InputNumber, Modal, Pagination, Select, Spin, Switch, Table, Tabs, Tag]) app.use(component)
app.use(router)
app.mount('#app')
