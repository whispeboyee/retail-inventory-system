<script setup>
import { computed, reactive, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import DateFilters from '../components/DateFilters.vue'
import ListPages from '../components/ListPages.vue'
import OperationNotice from '../components/OperationNotice.vue'
import QueryPanel from '../components/QueryPanel.vue'
import StatusTag from '../components/StatusTag.vue'
import { demo, pathId, request, useData, useList, useOperation } from '../api.js'
import { discountText, displayTime, lineTotal, money, paymentText, quantity, remaining, saleStatus, saleStatuses } from '../model.js'

const route = useRoute()
const router = useRouter()
const list = useList('/sales', { search: '', status: '', start_date: '', end_date: '' })
const { data, loading, draft, query, error, paginate, search, reset, refresh } = list
const id = computed(() => typeof route.query.id === 'string' ? route.query.id : '')
const detail = useData(() => id.value ? request(`/sales/${pathId(id.value)}`) : null, [id])
const current = computed(() => detail.data.value?.sales_no === id.value ? detail.data.value : null)
const form = reactive({})
const formError = ref('')
const confirm = ref(false)
const refundItems = computed(() => (current.value?.items || []).filter(row => Number(form[row.product_code]) !== 0 && form[row.product_code] != null).map(row => ({ ...row, quantity: form[row.product_code] })))
const operation = useOperation('refund', async () => {
  clear()
  await Promise.all([refresh(), detail.refresh()])
})
const blocked = computed(() => operation.busy.value || !!operation.pending.value)
const refundDestination = method => method === 'balance' ? '退回原客户卡内余额' : '由门店线下退款'
const columns = [['sales_no', '销售单号'], ['sales_date', '成交时间'], ['customer_name', '客户'], ['total', '成交金额'], ['status', '状态'], ['action', '操作']].map(([key, title]) => ({ key, title, dataIndex: key }))

function clear() { for (const key of Object.keys(form)) delete form[key]; formError.value = '' }
watch(id, () => { clear(); confirm.value = false }, { immediate: true })
function fillAll() { for (const row of current.value.items) form[row.product_code] = remaining(row); formError.value = '' }
function review() {
  formError.value = ''
  if (!refundItems.value.length) { formError.value = '请填写要退货的商品数量。'; return }
  const invalid = refundItems.value.find(row => !quantity(row.quantity) || row.quantity > remaining(current.value.items.find(original => original.product_code === row.product_code)))
  if (invalid) { formError.value = `请检查${invalid.product_name}的退货数量。`; return }
  confirm.value = true
}
function open(id) { return router.push({ query: { id } }) }
function close() { return router.replace({ query: {} }) }
async function submit() {
  if (blocked.value) return
  const items = refundItems.value.map(({ product_code, quantity }) => ({ product_code, quantity }))
  confirm.value = false
  await operation.start(`/sales/${pathId(id.value)}/refunds`, { items }, '原单退货')
}

watch(current, order => {
  const pending = operation.pending.value
  if (order && pending?.path === `/sales/${pathId(order.sales_no)}/refunds`) {
    for (const item of pending.body.items) form[item.product_code] = item.quantity
  }
})
</script>

<template>
  <div class="page-hero"><div><h1>销售记录与退货</h1><p>按原始销售单查询成交及历次退货。</p></div><RouterLink class="button primary" to="/sales/new">新建销售单</RouterLink></div>
  <OperationNotice v-if="!id" :operation="operation"><template #default="{ result }">退货编号 {{ result.request_no || result.operation_id }}<span v-if="result.refund_amount != null"> · 应退 {{ money(result.refund_amount) }}</span></template></OperationNotice>
  <section class="panel">
    <form class="filters" @submit.prevent="search"><a-input v-model:value="draft.search" aria-label="销售单号" placeholder="输入销售单号" allow-clear /><a-select v-model:value="draft.status" aria-label="销售状态" :options="['', ...saleStatuses].map(value => ({ value, label: value ? saleStatus(value) : '全部状态' }))" /><DateFilters :fields="draft" /><a-button type="primary" html-type="submit">查询</a-button><a-button @click="reset">重置</a-button></form>
    <div class="panel-body"><QueryPanel :loading="loading" :error="error" :empty="!data" @retry="refresh"><a-table :columns="columns" :data-source="data?.items || []" row-key="sales_no" :pagination="false" :scroll="{ x: 'max-content' }">
      <template #emptyText><a-empty description="未找到符合条件的销售单" /></template>
      <template #bodyCell="{ column, record }">
        <a-button v-if="column.key === 'sales_no'" type="link" class="table-link" @click="open(record.sales_no)">{{ record.sales_no }}</a-button><a-button v-else-if="column.key === 'action'" type="link" @click="open(record.sales_no)">查看详情</a-button>
        <StatusTag v-else-if="column.key === 'status'" :value="record.status" :label="saleStatus(record.status)" /><span v-else-if="column.key === 'total'" class="numeric">{{ money(record.total) }}</span><span v-else-if="column.key === 'sales_date'">{{ displayTime(record.sales_date) }}</span>
      </template>
    </a-table><ListPages :data="data" :query="query" @change="paginate" /></QueryPanel></div>
  </section>
  <a-modal :open="!!id && !confirm" :title="`销售单 ${id}`" :width="900" :footer="null" @cancel="close">
    <OperationNotice :operation="operation"><template #default="{ result }">退货编号 {{ result.request_no || result.operation_id }}<span v-if="result.refund_amount != null"> · 应退 {{ money(result.refund_amount) }}</span> · 退货已入账，{{ refundDestination(result.payment_method) }}。</template></OperationNotice>
    <QueryPanel :loading="detail.loading.value" :error="detail.error.value" :empty="!current" @retry="detail.refresh"><template v-if="current">
      <dl class="detail-grid"><div><dt>成交时间</dt><dd>{{ displayTime(current.sales_date) }}</dd></div><div><dt>客户</dt><dd>{{ current.customer_name }}</dd></div><div><dt>经办人</dt><dd>{{ current.employee_name }}</dd></div><div><dt>成交金额</dt><dd>{{ money(current.total) }}</dd></div><div v-if="!demo"><dt>支付方式</dt><dd>{{ paymentText(current.payment_method) }}</dd></div><div v-if="!demo && current.member_level_snapshot"><dt>成交时等级</dt><dd>{{ current.member_level_snapshot }} · {{ discountText(current.discount_bps) }}</dd></div><div><dt>状态</dt><dd><StatusTag :value="current.status" :label="saleStatus(current.status)" /></dd></div></dl>
      <div class="table-scroll"><table><thead><tr><th>商品</th><th>原售</th><th>已退</th><th>可退</th><th v-if="!demo && current.items.some(row => row.list_unit_price != null)">标准售价</th><th>成交单价</th><th>本次退货</th></tr></thead><tbody><tr v-for="row in current.items" :key="row.product_code"><td>{{ row.product_name }} <small>{{ row.product_code }}</small></td><td>{{ row.quantity }}</td><td>{{ row.refunded_quantity }}</td><td>{{ remaining(row) }}</td><td v-if="!demo && current.items.some(item => item.list_unit_price != null)">{{ row.list_unit_price == null ? "—" : money(row.list_unit_price) }}</td><td>{{ money(row.unit_price) }}</td><td><a-input-number v-model:value="form[row.product_code]" :aria-label="`${row.product_name}退货数量`" :placeholder="'0'" :min="0" :max="remaining(row)" :disabled="blocked || !remaining(row)" /></td></tr></tbody></table></div>
      <div v-if="current.items.some(row => remaining(row))" class="refund-bar"><a-button :disabled="blocked" @click="fillAll">退回全部剩余</a-button><span>应退 <strong>{{ money(lineTotal(refundItems, 'unit_price')) }}</strong></span><a-button type="primary" :disabled="blocked" @click="review">核对退货</a-button></div>
      <a-alert v-if="formError" type="error" show-icon :message="formError" class="spaced" />
      <section v-if="current.items.some(row => row.allocations?.length)" class="spaced-top"><h3>销售批次分配</h3><ul class="detail-list"><template v-for="row in current.items" :key="row.product_code"><li v-for="batch in row.allocations" :key="batch.purchase_no"><RouterLink :to="{ path: '/purchases', query: { id: batch.purchase_no } }">{{ batch.purchase_no }}</RouterLink> · {{ row.product_name }} · 分配 {{ batch.quantity }} · 已退 {{ batch.returned_quantity }} · 单位成本 {{ money(batch.unit_cost) }}</li></template></ul></section>
      <section class="spaced-top"><h3>退货历史</h3><div v-if="current.refunds?.length" class="refund-history"><div v-for="row in current.refunds" :key="row.request_no"><strong>{{ row.request_no }}</strong><p>{{ displayTime(row.occurred_at) }} · {{ row.employee_name }} · 应退 {{ money(row.refund_amount) }} · {{ refundDestination(row.payment_method) }}</p><p>{{ row.items.map(item => `${item.product_name} × ${item.quantity}`).join('、') }}</p></div></div><p v-else class="muted">暂无退货。</p></section>
    </template></QueryPanel>
  </a-modal>
  <a-modal v-model:open="confirm" title="确认原单退货" ok-text="确认退货入账" @ok="submit"><p>{{ current?.sales_no }} · 确认后将把以下商品退回库存。</p><ul class="detail-list"><li v-for="row in refundItems" :key="row.product_code">{{ row.product_name }} × {{ row.quantity }} · {{ money(lineTotal([row], 'unit_price')) }}</li></ul><p>应退 <strong>{{ money(lineTotal(refundItems, 'unit_price')) }}</strong>。{{ refundDestination(current?.payment_method) }}。</p></a-modal>
</template>
