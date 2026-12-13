import { onMounted, onScopeDispose, reactive, ref, watch } from 'vue'
import { request } from '#transport'
import { requestId } from './model.js'

export { request }
export const user = ref(null)
export const demo = __DEMO__
export const preview = import.meta.env.MODE === 'preview'
const offline = demo || preview
export const pathId = value => encodeURIComponent(value)

export function prepareSession() {
  return request('/auth/session')
}

export async function options(path, query = {}) {
  const size = 100
  const first = await request(path, { query: { ...query, page: 1, size } })
  const rest = await Promise.all(Array.from({ length: Math.max(0, Math.ceil(first.total / size) - 1) }, (_, index) => request(path, { query: { ...query, page: index + 2, size } })))
  return [...first.items, ...rest.flatMap(page => page.items)]
}

export function useData(load, deps = []) {
  const data = ref(null)
  const error = ref('')
  const loading = ref(true)
  let generation = 0
  async function refresh() {
    const id = ++generation
    loading.value = true
    error.value = ''
    try {
      const result = await load()
      if (id === generation) data.value = result
    } catch (cause) {
      if (id === generation) {
        error.value = cause.message
        data.value = null
      }
    } finally {
      if (id === generation) loading.value = false
    }
  }
  onMounted(refresh)
  if (deps.length) watch(deps, refresh)
  onScopeDispose(() => { generation += 1 })
  return { data, error, loading, refresh }
}

export function useList(path, initial = {}, extra = () => ({})) {
  const defaults = { page: 1, size: 10, ...initial }
  const draft = reactive({ ...initial })
  const query = reactive({ ...defaults })
  const fetch = useData(() => request(typeof path === 'function' ? path() : path, { query: { ...query, ...extra() } }))
  function search() {
    Object.assign(query, draft, { page: 1 })
    return fetch.refresh()
  }
  function reset() {
    Object.assign(draft, initial)
    return search()
  }
  function paginate(page, size) {
    Object.assign(query, { page, size })
    return fetch.refresh()
  }
  return { ...fetch, draft, query, search, reset, paginate }
}

const inMemory = new Map()

export function useOperation(scope, onSuccess = () => {}) {
  const key = `retail:pending:${scope}:${user.value?.employee_code}`
  const pending = ref(read())
  const busy = ref(false)
  const error = ref('')
  const result = ref(null)

  function read() {
    if (inMemory.has(key)) return inMemory.get(key)
    if (offline) return null
    try { return JSON.parse(sessionStorage.getItem(key)) } catch { return null }
  }
  function save(value) {
    pending.value = value
    inMemory.set(key, value)
    if (offline) return
    try {
      if (value) sessionStorage.setItem(key, JSON.stringify(value))
      else sessionStorage.removeItem(key)
    } catch { /* The in-memory copy remains available until reload. */ }
  }
  async function finish(data, current) {
    const completed = { ...current, result: data }
    result.value = completed
    save(null)
    await onSuccess(completed)
  }
  async function retry() {
    if (busy.value || !pending.value) return
    const current = pending.value
    busy.value = true
    error.value = ''
    try {
      const data = await request(current.path, { method: 'POST', body: current.body })
      await finish(data, current)
    } catch (cause) {
      error.value = scope === 'sale' && cause.status === 409
        ? `${cause.message}（操作编号 ${current.body.operation_id}）`
        : cause.message
      if (!cause.uncertain && ![401, 403].includes(cause.status)) save(null)
    } finally { busy.value = false }
  }
  async function start(path, body, label) {
    if (busy.value || pending.value) return
    result.value = null
    save({ path, body: { ...JSON.parse(JSON.stringify(body)), operation_id: requestId() }, label })
    return retry()
  }
  async function lookup() {
    if (busy.value || !pending.value) return
    const current = pending.value
    busy.value = true
    error.value = ''
    try {
      const data = await request(`/operations/${pathId(current.body.operation_id)}`)
      if (data.status === '成功') await finish(data, current)
      else if (data.status === '失败') {
        error.value = data.message || '本次操作失败，请检查后重新提交。'
        save(null)
      } else error.value = '正在处理，请稍后再次查询。'
    } catch (cause) {
      error.value = cause.status === 404 ? '暂未查到结果。可以按原编号重试。' : cause.message
    } finally { busy.value = false }
  }
  return { pending, result, error, busy, start, retry, lookup }
}
