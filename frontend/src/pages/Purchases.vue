<script setup>
import { computed, reactive, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import DateFilters from '../components/DateFilters.vue'
import Icon from '../components/Icon.vue'
import LineEditor from '../components/LineEditor.vue'
import ListPages from '../components/ListPages.vue'
import OperationNotice from '../components/OperationNotice.vue'
import QueryPanel from '../components/QueryPanel.vue'
import StatusTag from '../components/StatusTag.vue'
import { options, pathId, request, useData, useList, useOperation, user } from '../api.js'
import { can, displayTime, lineTotal, money, purchaseStatuses, quantity, validPrice } from '../model.js'

const route = useRoute()
const router = useRouter()
const defaultStatus = purchaseStatuses.includes(route.query.status) ? route.query.status : can(user.value, 'buyer') ? '待入库' : ''
const list = useList('/purchases', { search: '', status: defaultStatus, start_date: '', end_date: '' })
const { data, loading, draft, query, error, paginate, search, reset, refresh } = list
const orderId = computed(() => typeof route.query.id === 'string' ? route.query.id : '')
const detail = useData(() => orderId.value ? request(`/purchases/${pathId(orderId.value)}`) : null, [orderId])
const current = computed(() => detail.data.value?.purchase_no === orderId.value ? detail.data.value : null)
const catalog = useData(async () => {
  const [products, suppliers] = await Promise.all([options('/products'), options('/suppliers')])
  return { products, suppliers: suppliers.map(row => ({ value: row.supplier_code, label: row.supplier_name })) }
})
const editor = ref(null)
const confirm = ref(null)
const editBusy = ref(false)
const form = reactive({ supplier_code: undefined, remark: '', items: [] })
const formError = ref('')
const success = ref('')
const operation = useOperation('purchase', async () => {
  editor.value = null
  confirm.value = null
  await Promise.all([refresh(), detail.refresh(), catalog.refresh()])
})
const blocked = computed(() => operation.busy.value || !!operation.pending.value || editBusy.value)
const orders = [
  ['purchase_no', '采购单号'], ['supplier_name', '供应商'], ['purchase_date', '下单时间'], ['total', '采购合计'], ['status', '状态'], ['action', '操作'],
].map(([key, title]) => ({ key, title, dataIndex: key }))

function showDetail(id) { return router.push({ query: { ...route.query, id } }) }
function closeDetail() {
  const next = { ...route.query }
  delete next.id
  return router.replace({ query: next })
}

function edit(order) {
  if (blocked.value) return
  const carry = order?.items.map(({ product_code, quantity, unit_cost }) => ({ product_code, quantity, unit_cost }))
  Object.assign(form, { supplier_code: order?.supplier_code, remark: order?.remark || '', items: carry || [{ product_code: undefined, quantity: 1, unit_cost: '' }] })
  editor.value = order ? order.purchase_no : 'new'
  formError.value = ''
  success.value = ''
  catalog.refresh()
}

async function save() {
  if (blocked.value || catalog.loading.value || !catalog.data.value) return
  formError.value = ''
  if (!form.supplier_code || !form.items.length || form.items.some(item => !item.product_code || !quantity(item.quantity) || !validPrice(item.unit_cost))) {
    formError.value = '请选择供应商和商品。每行需填写正整数数量及两位小数以内的非负采购单价。'
    return
  }
  const body = { supplier_code: form.supplier_code, remark: form.remark.trim(), items: form.items }
  if (editor.value === 'new') {
    editor.value = null
    await operation.start('/purchases', body, '创建采购单')
    if (operation.error.value && !operation.pending.value) editor.value = 'new'
    return
  }
  editBusy.value = true
  try {
    await request(`/purchases/${pathId(editor.value)}`, { method: 'PATCH', body })
    success.value = '待入库明细已更新。'
    editor.value = null
    await Promise.all([refresh(), detail.refresh()])
  } catch (cause) { formError.value = cause.message } finally { editBusy.value = false }
}

const confirmLabel = computed(() => confirm.value === 'receive' ? '确认入库' : current.value?.status === '已入库' ? '整单冲销' : '取消采购')
async function submitAction() {
  if (blocked.value || !confirm.value || !current.value) return
  const action = confirm.value
  const id = current.value.purchase_no
  const label = confirmLabel.value
  const expected_status = current.value.status
  confirm.value = null
  await operation.start(`/purchases/${pathId(id)}/${action}`, { expected_status }, label)
}
watch(orderId, () => { confirm.value = null })
</script>

<template>
  <div class="page-hero workbench-hero"><div><h1>采购管理</h1><p>维护采购明细，按实际到货确认入库。</p></div><a-button type="primary" size="large" :disabled="blocked" @click="edit()"><Icon name="plus" /> 新建采购单</a-button></div>
  <OperationNotice v-if="!orderId" :operation="operation"><template #default="{ result }"><RouterLink v-if="result.purchase_no || result.source_no" :to="{ query: { ...route.query, id: result.purchase_no || result.source_no } }">查看 {{ result.purchase_no || result.source_no }}</RouterLink></template></OperationNotice>
  <a-alert v-if="success" type="success" :message="success" show-icon class="spaced" />
  <section class="panel">
    <form class="filters" @submit.prevent="search"><a-input v-model:value="draft.search" aria-label="搜索采购单" placeholder="采购单号或供应商" allow-clear /><a-select v-model:value="draft.status" aria-label="采购状态" :options="['', ...purchaseStatuses].map(value => ({ value, label: value || '全部状态' }))" /><DateFilters :fields="draft" /><a-button type="primary" html-type="submit">查询</a-button><a-button @click="reset">重置</a-button></form>
    <div class="panel-body"><QueryPanel :loading="loading" :error="error" :empty="!data" @retry="refresh">
      <a-table :columns="orders" :data-source="data?.items || []" row-key="purchase_no" :pagination="false" :scroll="{ x: 'max-content' }"><template #emptyText><a-empty description="未找到符合条件的采购单" /></template>
        <template #bodyCell="{ column, record }">
          <a-button v-if="column.key === 'purchase_no'" type="link" class="table-link" @click="showDetail(record.purchase_no)">{{ record.purchase_no }}</a-button>
          <a-button v-else-if="column.key === 'action'" type="link" @click="showDetail(record.purchase_no)">查看详情</a-button>
          <StatusTag v-else-if="column.key === 'status'" :value="record.status" />
          <span v-else-if="column.key === 'total'" class="numeric">{{ money(record.total) }}</span><span v-else-if="column.key === 'purchase_date'">{{ displayTime(record.purchase_date) }}</span>
        </template>
      </a-table><ListPages :data="data" :query="query" @change="paginate" />
    </QueryPanel></div>
  </section>

  <a-modal :open="!!orderId && !editor && !confirm" :title="`采购单 ${orderId}`" :width="820" :footer="null" @cancel="closeDetail">
    <OperationNotice :operation="operation"><template #default="{ result }"><RouterLink v-if="(result.purchase_no || result.source_no) && (result.purchase_no || result.source_no) !== orderId" :to="{ query: { ...route.query, id: result.purchase_no || result.source_no } }">查看 {{ result.purchase_no || result.source_no }}</RouterLink><span v-else>{{ orderId }}</span></template></OperationNotice>
    <QueryPanel :loading="detail.loading.value" :error="detail.error.value" :empty="!current" @retry="detail.refresh">
      <template v-if="current">
        <dl class="detail-grid"><div><dt>供应商</dt><dd>{{ current.supplier_name }}</dd></div><div><dt>开单人</dt><dd>{{ current.employee_name }}</dd></div><div><dt>状态</dt><dd><StatusTag :value="current.status" /></dd></div><div><dt>下单时间</dt><dd>{{ displayTime(current.purchase_date) }}</dd></div><div><dt>实际入库时间</dt><dd>{{ displayTime(current.received_at) }}</dd></div><div><dt>采购合计</dt><dd>{{ money(current.total) }}</dd></div><div v-if="current.remark"><dt>备注</dt><dd>{{ current.remark }}</dd></div></dl>
        <div class="table-scroll"><table><thead><tr><th>商品</th><th>数量</th><th>采购单价</th><th>小计</th><th>批次余量</th></tr></thead><tbody><tr v-for="item in current.items" :key="item.product_code"><td>{{ item.product_name }} <small>{{ item.product_code }}</small></td><td>{{ item.quantity }}</td><td>{{ money(item.unit_cost) }}</td><td>{{ money(lineTotal([item], 'unit_cost')) }}</td><td>{{ item.remaining_quantity ?? '—' }}</td></tr></tbody></table></div>
        <h3 class="spaced-top">关联库存流水</h3><ul v-if="current.transactions?.length" class="detail-list"><li v-for="row in current.transactions" :key="row.transaction_id">{{ displayTime(row.transaction_time) }} · {{ row.transaction_type }} · {{ row.product_name }} · {{ row.quantity_change > 0 ? '+' : '' }}{{ row.quantity_change }}</li></ul><p v-else class="muted">本单暂无库存变动。</p>
        <h3>操作记录</h3><ul v-if="current.operations?.length" class="detail-list"><li v-for="row in current.operations" :key="row.operation_id">{{ displayTime(row.occurred_at) }} · {{ row.employee_name }} · {{ row.action }} · {{ row.status }} <span v-if="row.message">（{{ row.message }}）</span></li></ul><p v-else class="muted">暂无操作记录。</p>
        <div class="actions modal-actions"><a-button v-if="current.status === '待入库'" :disabled="blocked" @click="edit(current)">编辑明细</a-button><a-button v-if="current.status === '待入库'" :disabled="blocked" danger @click="confirm = 'cancel'">取消采购</a-button><a-button v-if="current.status === '待入库'" type="primary" :disabled="blocked" @click="confirm = 'receive'">确认入库</a-button><a-button v-if="current.status === '已入库' && can(user, 'manager')" :disabled="blocked" danger @click="confirm = 'cancel'">整单冲销</a-button></div>
      </template>
    </QueryPanel>
  </a-modal>

  <a-modal :open="!!editor" :title="editor === 'new' ? '新建采购单' : '编辑待入库采购'" :width="860" ok-text="保存采购单" :ok-button-props="{ disabled: catalog.loading.value || !catalog.data.value || blocked }" :confirm-loading="editBusy" @cancel="editor = null" @ok="save">
    <a-alert v-if="formError || operation.error.value" type="error" show-icon :message="formError || operation.error.value" class="spaced" />
    <QueryPanel :loading="catalog.loading.value" :error="catalog.error.value" :empty="!catalog.data.value" @retry="catalog.refresh">
      <div v-if="catalog.data.value" class="record-form"><label><span>供应商</span><a-select v-model:value="form.supplier_code" aria-label="供应商" show-search option-filter-prop="label" :options="catalog.data.value.suppliers" /></label><label><span>备注</span><a-input v-model:value="form.remark" maxlength="255" /></label></div>
      <LineEditor v-if="catalog.data.value" :items="form.items" :products="catalog.data.value.products" purchase :disabled="blocked || catalog.loading.value" />
    </QueryPanel>
  </a-modal>

  <a-modal :open="!!confirm" :title="confirmLabel" :ok-text="confirmLabel" :ok-button-props="{ danger: confirm === 'cancel', disabled: blocked }" @cancel="confirm = null" @ok="submitAction">
    <template v-if="current"><p>{{ current.purchase_no }} · {{ current.supplier_name }}</p><p>{{ confirm === 'receive' ? '确认后按以下数量增加库存。' : current.status === '已入库' ? '冲销将扣回以下数量。有未退回的销售占用时，整单冲销会被拒绝。' : '取消后库存无变动，原单仍可查询。' }}</p><ul class="detail-list"><li v-for="item in current.items" :key="item.product_code">{{ item.product_name }} · {{ confirm === 'receive' ? '+' : current.status === '已入库' ? '−' : '' }}{{ item.quantity }}<span v-if="confirm === 'cancel' && current.status === '待入库'">（原订数量）</span></li></ul></template>
  </a-modal>
</template>
