<script setup>
import { reactive, ref } from 'vue'
import Icon from '../components/Icon.vue'
import ListPages from '../components/ListPages.vue'
import QueryPanel from '../components/QueryPanel.vue'
import { demo, pathId, preview, request, useList } from '../api.js'
import { roleNames, staffRoles, staffJobTitles } from '../model.js'

const { data, loading, error, draft, query, search, reset, paginate, refresh } = useList('/accounts', { search: '' })
const current = ref(null)
const busy = ref(false)
const formError = ref('')
const success = ref('')
const employeeOpen = ref(false)
const employeeBusy = ref(false)
const employeeError = ref('')
const addedEmployee = ref(null)
const emptyEmployee = () => ({ employee_code: '', employee_name: '', job_title: undefined, phone: '', hire_date: '', is_active: true })
const employeeForm = reactive(emptyEmployee())
const form = reactive({ username: '', password: '', role: undefined, is_enabled: true })
const roleOptions = staffRoles.map(value => ({ value, label: roleNames[value] }))
const jobTitleOptions = staffJobTitles.map(value => ({ value, label: value }))
const columns = [['employee_code', '工号'], ['employee_name', '员工'], ['is_active', '在职状态'], ['username', '登录名'], ['role', '应用岗位'], ['is_enabled', '账号状态'], ['action', '操作']].map(([key, title]) => ({ key, title, dataIndex: key }))
function show(row) {
  if (row.role === 'manager') return
  Object.assign(form, { username: row.username || '', password: '', role: row.role || undefined, is_enabled: row.is_enabled ?? true })
  formError.value = ''
  current.value = row
}
function openEmployee() {
  Object.assign(employeeForm, emptyEmployee())
  employeeError.value = ''
  employeeOpen.value = true
}
async function addEmployee() {
  if (!employeeOpen.value || employeeBusy.value) return
  employeeError.value = ''
  const employeeCode = employeeForm.employee_code.trim()
  const employeeName = employeeForm.employee_name.trim()
  if (!employeeCode || !employeeName) {
    employeeError.value = '请填写工号和姓名。'
    return
  }
  if (!staffJobTitles.includes(employeeForm.job_title)) {
    employeeError.value = '岗位名称请选择采购员或收银员。'
    return
  }
  employeeBusy.value = true
  try {
    const employee = await request('/employees', {
      method: 'POST',
      body: {
        employee_code: employeeCode, employee_name: employeeName,
        job_title: employeeForm.job_title, phone: employeeForm.phone.trim() || null,
        hire_date: employeeForm.hire_date || null, is_active: employeeForm.is_active,
      },
    })
    addedEmployee.value = employee
    success.value = `已添加员工 ${employee.employee_name}（${employee.employee_code}）。`
    employeeOpen.value = false
    draft.search = employee.employee_code
    await search()
  } catch (cause) { employeeError.value = cause.message } finally { employeeBusy.value = false }
}
async function save() {
  if (!current.value || busy.value) return
  const username = form.username.trim().toLowerCase()
  formError.value = ''
  if (!/^[a-z0-9._-]{1,64}$/.test(username) || !form.role) { formError.value = '选择岗位，登录名须为 1–64 位英文字母、数字、点、下划线或连字符。'; return }
  if ((!current.value.username || form.password) && form.password.length < 8) { formError.value = '请设置至少 8 位的密码。'; return }
  const employee = current.value.employee_code
  busy.value = true
  try {
    await request(`/accounts/${pathId(employee)}`, { method: 'PUT', body: { username, role: form.role, is_enabled: form.is_enabled, ...(form.password ? { password: form.password } : {}) } })
    success.value = '员工账号已保存。'
    addedEmployee.value = null
    current.value = null
    form.password = ''
    await refresh()
  } catch (cause) { formError.value = cause.message } finally { busy.value = false }
}
</script>

<template>
  <div class="page-hero"><div><h1>员工账号</h1><p>为在职员工开通采购员或收银员账号。店长账号由初始化时设定。</p></div><div class="actions"><RouterLink class="button" to="/records">打开基础档案</RouterLink><a-button type="primary" size="large" :disabled="employeeBusy" @click="openEmployee"><Icon name="plus" /> 新增员工</a-button></div></div>
  <a-alert v-if="success" :message="success" type="success" show-icon class="spaced" closable @close="success = ''; addedEmployee = null">
    <template v-if="addedEmployee?.is_active" #action><a-button @click="show(addedEmployee)">创建登录账号</a-button></template>
  </a-alert>
  <section class="panel"><form class="filters" @submit.prevent="search"><a-input v-model:value="draft.search" aria-label="搜索员工账号" placeholder="工号、员工姓名或登录名" allow-clear /><a-button type="primary" html-type="submit">查询</a-button><a-button @click="reset">重置</a-button></form>
    <div class="panel-body"><QueryPanel :loading="loading" :error="error" :empty="!data" @retry="refresh"><a-table :columns="columns" :data-source="data?.items || []" row-key="employee_code" :pagination="false" :scroll="{ x: 'max-content' }"><template #emptyText><a-empty description="未找到符合条件的员工" /></template><template #bodyCell="{ column, record }">
      <span v-if="column.key === 'action' && record.role === 'manager'" class="muted">店长账号受保护</span><a-button v-else-if="column.key === 'action'" type="link" :disabled="!record.username && !record.is_active" @click="show(record)">{{ record.username ? '编辑账号' : '创建账号' }}</a-button><span v-else-if="column.key === 'is_active'">{{ record.is_active ? '在职' : '停用' }}</span><a-tag v-else-if="column.key === 'is_enabled' && record.username" :color="record.is_enabled ? 'green' : undefined">{{ record.is_enabled ? '已启用' : '已停用' }}</a-tag><span v-else-if="column.key === 'is_enabled'">未开户</span><span v-else-if="column.key === 'role'">{{ roleNames[record.role] || '—' }}</span><span v-else-if="column.key === 'username'">{{ record.username || '—' }}</span>
    </template></a-table><ListPages :data="data" :query="query" @change="paginate" /></QueryPanel></div>
  </section>
  <a-modal v-model:open="employeeOpen" title="新增员工" ok-text="保存员工" :confirm-loading="employeeBusy" :closable="!employeeBusy" :mask-closable="false" :keyboard="!employeeBusy" :cancel-button-props="{ disabled: employeeBusy }" @ok="addEmployee">
    <a-alert v-if="employeeError" class="spaced" type="error" :message="employeeError" show-icon />
    <p class="muted spaced">工号、姓名和岗位名称必填。保存后可为员工创建登录账号。</p>
    <form class="record-form" @submit.prevent="addEmployee">
      <label><span>工号</span><a-input v-model:value="employeeForm.employee_code" maxlength="20" :readonly="employeeBusy" /></label>
      <label><span>姓名</span><a-input v-model:value="employeeForm.employee_name" maxlength="60" :readonly="employeeBusy" /></label>
      <label><span>岗位名称</span><a-select v-model:value="employeeForm.job_title" :options="jobTitleOptions" aria-label="岗位名称" aria-required="true" placeholder="请选择岗位" :disabled="employeeBusy" /></label>
      <label><span>联系电话</span><a-input v-model:value="employeeForm.phone" type="tel" maxlength="30" :readonly="employeeBusy" /></label>
      <label><span>入职日期</span><input v-model="employeeForm.hire_date" type="date" :readonly="employeeBusy" /></label>
      <label><span>在职状态</span><a-switch v-model:checked="employeeForm.is_active" aria-label="在职状态" checked-children="在职" un-checked-children="停用" :disabled="employeeBusy" /></label>
    </form>
  </a-modal>
  <a-modal :open="!!current" :title="`员工账号 · ${current?.employee_name || ''}`" ok-text="保存账号" :confirm-loading="busy" @ok="save" @cancel="current = null; form.password = ''">
    <a-alert v-if="formError" class="spaced" type="error" :message="formError" show-icon /><p v-if="demo || preview" class="muted">请设置演示专用密码。刷新页面会恢复初始账号。</p>
    <form class="record-form" @submit.prevent="save"><label><span>登录名</span><a-input v-model:value="form.username" autocomplete="off" maxlength="64" /></label><label><span>密码</span><a-input-password v-model:value="form.password" autocomplete="new-password" :placeholder="current?.username ? '留空保留原密码' : '至少 8 位'" /></label><label><span>应用岗位</span><a-select v-model:value="form.role" :options="roleOptions" aria-label="应用岗位" /></label><label><span>账号状态</span><a-switch v-model:checked="form.is_enabled" checked-children="启用" un-checked-children="停用" aria-label="账号状态" /></label></form>
  </a-modal>
</template>
