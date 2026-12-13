<script setup>
import { computed, reactive, ref, watch } from 'vue'
import Icon from '../components/Icon.vue'
import MemberLevels from '../components/MemberLevels.vue'
import RechargeDialog from '../components/RechargeDialog.vue'
import ListPages from '../components/ListPages.vue'
import QueryPanel from '../components/QueryPanel.vue'
import StatusTag from '../components/StatusTag.vue'
import { demo, options, pathId, request, useList, user } from '../api.js'
import { can, catalog, money, staffJobTitles, validPrice } from '../model.js'

const resources = computed(() => Object.keys(catalog).filter(resource => !(resource === 'employees' && !can(user.value, 'manager')) && !(resource === 'suppliers' && can(user.value, 'cashier')) && !(resource === 'customers' && can(user.value, 'buyer'))))
const active = ref('products')
const levelSettings = computed(() => active.value === 'member-levels')
const rechargeOpen = ref(false)
const rechargeCustomer = ref(null)
function openRecharge(row) {
  rechargeCustomer.value = row
  rechargeOpen.value = true
}
const fields = computed(() => (catalog[active.value]?.fields || []).filter(([key]) => !(key === 'phone' && active.value === 'customers' && can(user.value, 'cashier')) && !(key === 'purchase_price' && can(user.value, 'cashier'))))
const code = computed(() => fields.value[0]?.[0])
const canEdit = computed(() => can(user.value, 'manager'))
const canCreate = computed(() => !levelSettings.value && (canEdit.value || (active.value === 'customers' && can(user.value, 'cashier'))))
const list = useList(() => `/${active.value}`, { search: '', status: '' })
const { data, loading, error, refresh, draft, query, search, reset, paginate } = list
watch(active, () => { data.value = null; if (!levelSettings.value) reset() })

const modal = ref(false)
const busy = ref(false)
const formError = ref('')
const success = ref('')
const mode = ref('')
const lookups = ref({})
const form = reactive({})
const originalJobTitle = ref(null)
const editable = computed(() => mode.value !== 'view')
const managerEmployeeLocked = computed(() => active.value === 'employees' && mode.value === 'edit' && form.employee_code === user.value?.employee_code)
const formFields = computed(() => editable.value && active.value === 'customers' && can(user.value, 'cashier') ? catalog.customers.fields : fields.value)
const columns = computed(() => [...fields.value.filter(([key]) => !['description', 'address', 'hire_date', 'phone', 'supplier_code'].includes(key)).map(([key, title]) => ({ key, title, dataIndex: key })), ...(!demo && active.value === 'customers' ? [{ title: '卡内余额', key: 'balance', dataIndex: 'balance' }] : []), { title: '操作', key: 'action', width: active.value === 'customers' && !demo ? 160 : 112 }])

async function show(target, row = {}) {
  mode.value = target
  formError.value = ''
  for (const key of Object.keys(form)) delete form[key]
  for (const [key, , type, initial] of formFields.value) form[key] = row[key] ?? initial ?? (type === 'categories' || type === 'suppliers' ? undefined : '')
  originalJobTitle.value = row.job_title
  if (active.value === 'employees' && editable.value && !managerEmployeeLocked.value && !staffJobTitles.includes(form.job_title)) {
    form.job_title = undefined
  }
  Object.assign(form, { category_name: row.category_name, supplier_name: row.supplier_name })
  modal.value = true
  if (active.value === 'products' && editable.value) {
    busy.value = true
    try {
      const [categories, suppliers] = await Promise.all([options('/categories'), options('/suppliers')])
      lookups.value = {
        categories: categories.map(row => ({ value: row.category_code, label: row.category_name })),
        suppliers: suppliers.map(row => ({ value: row.supplier_code, label: row.supplier_name })),
      }
    } catch (cause) { formError.value = cause.message } finally { busy.value = false }
  }
}

function displayed(key, value, row) {
  if (key === 'category_code' && active.value === 'products') return row.category_name || value || '—'
  if (key === 'supplier_code') return row.supplier_name || value || '—'
  if (key === 'is_active') return value ? '在职' : '停用'
  if (['purchase_price', 'selling_price', 'balance'].includes(key)) return value == null || value === '' ? '—' : money(value)
  return value === '' || value == null ? '—' : value
}

async function save() {
  if (!editable.value) { modal.value = false; return }
  if (busy.value) return
  formError.value = ''
  const creating = mode.value === 'new'
  const writable = formFields.value.filter(([key, , type]) => {
    if (type === 'readonly' || (!creating && type === 'code')) return false
    if (key === 'is_active' && managerEmployeeLocked.value) return false
    if (key === 'job_title') return creating || (!managerEmployeeLocked.value && form[key] !== undefined && form[key] !== originalJobTitle.value)
    return true
  })
  for (const [key, label, type] of writable) {
    if (['required', 'code', 'categories'].includes(type) && !String(form[key] ?? '').trim()) { formError.value = `请填写${label}。`; return }
    if (key === 'job_title' && !staffJobTitles.includes(form[key])) { formError.value = '岗位名称请选择采购员或收银员。'; return }
    if (type === 'code' && String(form[key]).trim().length > (active.value === 'products' ? 40 : 20)) { formError.value = `${label}长度超出限制。`; return }
    if (type === 'money' && !validPrice(form[key])) { formError.value = `${label}应为两位小数以内的非负金额。`; return }
    if (type === 'number' && (!Number.isInteger(form[key]) || form[key] < 0)) { formError.value = `${label}应为非负整数。`; return }
  }
  const body = Object.fromEntries(writable.map(([key, , type]) => [key, typeof form[key] === 'string' ? (form[key].trim() || null) : form[key] ?? (typeof type === 'string' ? null : undefined)]))
  busy.value = true
  try {
    await request(`/${active.value}${creating ? '' : `/${pathId(form[code.value])}`}`, { method: creating ? 'POST' : 'PATCH', body })
    success.value = `${catalog[active.value].label}档案已保存。`
    modal.value = false
    await refresh()
  } catch (cause) { formError.value = cause.message } finally { busy.value = false }
}
</script>

<template>
  <div class="page-hero"><div><h1>基础档案</h1><p>查询并维护商品、分类及门店往来档案。</p></div><a-button v-if="canCreate" type="primary" size="large" @click="show('new')"><Icon name="plus" /> 新增{{ catalog[active].label }}</a-button></div>
  <a-alert v-if="success" class="spaced" type="success" :message="success" show-icon closable @close="success = ''" />
  <RechargeDialog v-if="!demo && can(user, 'manager', 'cashier')" v-model:open="rechargeOpen" :customer="rechargeCustomer" @completed="active === 'customers' && refresh()" />
  <section class="panel">
    <a-tabs v-model:active-key="active" class="panel-tabs"><a-tab-pane v-for="resource in resources" :key="resource" :tab="catalog[resource].label" /><a-tab-pane v-if="!demo && canEdit" key="member-levels" tab="会员等级" /></a-tabs>
    <MemberLevels v-if="levelSettings" />
    <template v-else>
    <form class="filters" @submit.prevent="search"><a-input v-model:value="draft.search" aria-label="搜索档案" placeholder="输入编码或名称" allow-clear /><a-select v-if="active === 'products'" v-model:value="draft.status" aria-label="商品状态"><a-select-option value="">全部状态</a-select-option><a-select-option value="在售">在售</a-select-option><a-select-option value="停售">停售</a-select-option></a-select><a-button type="primary" html-type="submit">查询</a-button><a-button @click="reset">重置</a-button></form>
    <div class="panel-body"><QueryPanel :loading="loading" :error="error" :empty="!data" @retry="refresh">
      <a-table :columns="columns" :data-source="data?.items || []" :row-key="code" :pagination="false" :scroll="{ x: 'max-content' }">
        <template #emptyText><a-empty description="未找到符合条件的档案" /></template>
        <template #bodyCell="{ column, record }"><template v-if="column.key === 'action'"><a-button type="link" @click="show(canEdit ? 'edit' : 'view', record)">{{ canEdit ? '编辑' : '查看' }}</a-button><a-button v-if="!demo && active === 'customers'" type="link" @click="openRecharge(record)">充值</a-button></template><StatusTag v-else-if="column.key === 'status'" :value="record.status" /><template v-else>{{ displayed(column.key, record[column.key], record) }}</template></template>
      </a-table><ListPages :data="data" :query="query" @change="paginate" />
    </QueryPanel></div>
    </template>
  </section>
  <a-modal v-model:open="modal" :title="`${{ new: '新增', edit: '编辑', view: '查看' }[mode]}${catalog[active]?.label || ''}`" :confirm-loading="busy" :ok-text="editable ? '保存' : '关闭'" @ok="save">
    <a-alert v-if="formError" type="error" :message="formError" show-icon class="spaced" />
    <form class="record-form" @submit.prevent="save">
      <label v-for="[key, label, type] in formFields.filter(([, , t]) => t !== 'readonly' || mode !== 'new')" :key="key"><span>{{ label }}</span>
        <span v-if="!editable || type === 'readonly' || (mode === 'edit' && type === 'code')" class="field-value">{{ displayed(key, form[key], form) }}</span>
        <a-select v-else-if="type === 'categories' || type === 'suppliers'" v-model:value="form[key]" :options="lookups[type] || []" :aria-label="label" :allow-clear="type === 'suppliers'" show-search option-filter-prop="label" />
        <span v-else-if="key === 'job_title' && managerEmployeeLocked" class="field-value">店长</span>
        <a-select v-else-if="key === 'job_title'" v-model:value="form[key]" :aria-label="label" :aria-required="mode === 'new' ? 'true' : undefined" :options="type.map(value => ({ value, label: value }))" :placeholder="originalJobTitle ? `原岗位「${originalJobTitle}」` : '请选择岗位'" />
        <a-select v-else-if="Array.isArray(type)" v-model:value="form[key]" :aria-label="label" :options="type.map(value => ({ value, label: value }))" />
        <span v-else-if="key === 'is_active' && managerEmployeeLocked" class="field-value">在职（店长档案须保持在职）</span>
        <a-switch v-else-if="type === 'boolean'" v-model:checked="form[key]" :aria-label="label" checked-children="在职" un-checked-children="停用" />
        <a-input-number v-else-if="type === 'number'" v-model:value="form[key]" :min="0" :max="2147483647" :aria-label="label" />
        <input v-else-if="type === 'date'" v-model="form[key]" type="date" :aria-label="label" />
        <a-input v-else v-model:value="form[key]" :aria-label="label" :inputmode="type === 'money' ? 'decimal' : undefined" />
      </label>
    </form>
  </a-modal>
</template>
