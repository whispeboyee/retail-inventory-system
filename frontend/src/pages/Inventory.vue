<script setup>
import { computed, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import DateFilters from '../components/DateFilters.vue'
import ListPages from '../components/ListPages.vue'
import QueryPanel from '../components/QueryPanel.vue'
import StatusTag from '../components/StatusTag.vue'
import { request, useData, useList, user } from '../api.js'
import { can, displayTime, money } from '../model.js'

const route = useRoute()
const router = useRouter()
const tabs = computed(() => ({
  stock: '现存量',
  alerts: '库存预警',
  ledger: '库存流水',
  ...(can(user.value, 'manager') ? { reconciliation: '库存对账' } : {}),
}))
const active = computed({
  get: () => Object.hasOwn(tabs.value, route.query.tab) ? route.query.tab : 'stock',
  set: tab => router.replace({ query: { tab } }),
})
const initSearch = typeof route.query.search === 'string' ? route.query.search : ''
const list = useList(() => active.value === 'stock' ? '/inventory' : `/inventory/${active.value}`, { search: initSearch, status: '', start_date: '', end_date: '', differences: '' })
const { data, error, loading, draft, query, refresh, search, reset, paginate } = list
watch([active, () => route.query.search], () => {
  data.value = null
  Object.assign(draft, { search: route.query.search || '', status: '', start_date: '', end_date: '', differences: '' })
  search()
})
const statuses = computed(() => active.value === 'ledger' ? ['采购入库', '采购冲销', '销售出库', '销售退货', '库存调整'] : active.value === 'alerts' ? ['缺货', '库存偏低'] : ['正常', '库存偏低', '缺货', '停售'])
const columns = computed(() => {
  const fields = active.value === 'ledger' ? [['transaction_time', '业务时间'], ['product_name', '商品'], ['transaction_type', '类型'], ['quantity_change', '库存变动'], ['source_no', '来源单据'], ['related_no', '关联销售单']]
    : [['product_code', 'SKU'], ['product_name', '商品名称'], ['category_name', '分类'], ['stock_quantity', '账面库存'], ['safety_stock', '安全库存'],
      ...(active.value === 'reconciliation' ? [['batch_quantity', '批次余量'], ['ledger_quantity', '流水净额'], ['batch_difference', '批次差值'], ['ledger_difference', '流水差值']] : [['stock_status', '库存状态']]),
      ['action', '操作']]
  return fields.map(([key, title]) => ({ key, title, dataIndex: key }))
})
const product = ref(null)
const batchPage = ref(1)
const batches = useData(() => product.value ? request('/inventory/batches', { query: { product_code: product.value.product_code, size: 10, page: batchPage.value } }) : null, [product, batchPage])
function showBatches(row) { batchPage.value = 1; batches.data.value = null; product.value = row }
const purchaseLink = row => ({ path: '/purchases', query: { id: row.source_no } })
const salesLink = id => ({ path: '/sales', query: { id } })
const signed = value => value > 0 ? `+${value}` : value
function ledger(code) { router.push({ query: { tab: 'ledger', search: code } }) }
</script>

<template>
  <div class="page-hero"><div><h1>库存管理</h1><p>查看当前库存、安全库存和批次流转。</p></div></div>
  <section class="panel">
    <a-tabs v-model:active-key="active" class="panel-tabs"><a-tab-pane v-for="[id, name] in Object.entries(tabs)" :key="id" :tab="name" /></a-tabs>
    <form class="filters" @submit.prevent="search">
      <a-input v-model:value="draft.search" aria-label="搜索商品或单据" :placeholder="['ledger', 'reconciliation'].includes(active) ? '商品、SKU 或单据编号' : '商品名称或 SKU'" allow-clear />
      <a-select v-if="active !== 'reconciliation'" v-model:value="draft.status" aria-label="库存状态或流水类型" :options="['', ...statuses].map(value => ({ value, label: value || (active === 'ledger' ? '全部类型' : '全部状态') }))" />
      <DateFilters v-if="active === 'ledger'" :fields="draft" /><label v-if="active === 'reconciliation'" class="check-field"><input v-model="draft.differences" type="checkbox" true-value="1" false-value="" /> 仅显示差异商品</label>
      <a-button html-type="submit" type="primary">查询</a-button><a-button @click="reset">重置</a-button>
    </form>
    <div class="panel-body"><QueryPanel :loading="loading" :error="error" :empty="!data" @retry="refresh">
      <a-table :columns="columns" :data-source="data?.items || []" :row-key="active === 'ledger' ? 'transaction_id' : 'product_code'" :pagination="false" :scroll="{ x: 'max-content' }"><template #emptyText><a-empty :description="active === 'alerts' ? '当前没有符合条件的库存预警' : '未找到结果'" /></template>
        <template #bodyCell="{ column, record }">
          <StatusTag v-if="column.key === 'stock_status'" :value="record.stock_status" />
          <template v-else-if="column.key === 'action'"><a-button type="link" @click="showBatches(record)">查看批次</a-button><a-button type="link" @click="ledger(record.product_code)">查看流水</a-button></template>
          <span v-else-if="column.key === 'transaction_time'">{{ displayTime(record.transaction_time) }}</span>
          <span v-else-if="['quantity_change', 'batch_difference', 'ledger_difference'].includes(column.key)" class="numeric" :class="{ negative: record[column.key] !== 0 && (column.key !== 'quantity_change' || record[column.key] < 0) }">{{ signed(record[column.key]) }}</span>
          <template v-else-if="column.key === 'source_no'">
            <RouterLink v-if="record.source_no && record.transaction_type.startsWith('采购')" :to="purchaseLink(record)">{{ record.source_no }}</RouterLink>
            <RouterLink v-else-if="can(user, 'manager') && (record.related_no || (record.source_no && record.transaction_type === '销售出库'))" :to="salesLink(record.related_no || record.source_no)">{{ record.source_no }}</RouterLink>
            <span v-else>{{ record.source_no || '—' }}</span>
          </template>
          <template v-else-if="column.key === 'related_no'"><RouterLink v-if="record.related_no && can(user, 'manager')" :to="salesLink(record.related_no)">{{ record.related_no }}</RouterLink><span v-else>{{ record.related_no || '—' }}</span></template>
        </template>
      </a-table><ListPages :data="data" :query="query" @change="paginate" />
      <section v-if="active === 'reconciliation' && data" class="spaced-top">
        <h3>销售明细批次差异</h3>
        <div v-if="data.sales_differences.length" class="table-scroll">
          <table>
            <thead><tr><th>原销售单</th><th>商品</th><th>销售净数量</th><th>批次净分配</th><th>净差值</th><th>原售差值</th><th>退回差值</th></tr></thead>
            <tbody>
              <tr v-for="row in data.sales_differences" :key="JSON.stringify([row.sales_no, row.product_code])">
                <td><RouterLink :to="salesLink(row.sales_no)">{{ row.sales_no }}</RouterLink></td>
                <td>{{ row.product_name }} · {{ row.product_code }}</td><td>{{ row.net_quantity }}</td><td>{{ row.allocated_quantity }}</td>
                <td v-for="(difference, index) in [row.net_quantity - row.allocated_quantity, row.sold_difference, row.returned_difference]" :key="index" :class="{ negative: difference !== 0 }">{{ signed(difference) }}</td>
              </tr>
            </tbody>
          </table>
        </div>
        <p v-else class="muted">当前查询没有销售明细批次差异。</p>
      </section>
    </QueryPanel></div>
  </section>
  <a-modal :open="!!product" :title="`采购批次 · ${product?.product_name || ''}`" :width="730" :footer="null" @cancel="product = null"><QueryPanel :loading="batches.loading.value" :error="batches.error.value" :empty="!batches.data.value" @retry="batches.refresh">
    <div v-if="batches.data.value?.items.length" class="table-scroll"><table><thead><tr><th>采购单号</th><th>实际入库</th><th>原始数量</th><th>批次余量</th><th>单位成本</th></tr></thead><tbody><tr v-for="row in batches.data.value.items" :key="row.purchase_no"><td><RouterLink :to="{ path: '/purchases', query: { id: row.purchase_no } }">{{ row.purchase_no }}</RouterLink></td><td>{{ displayTime(row.received_at) }}</td><td>{{ row.quantity }}</td><td>{{ row.remaining_quantity }}</td><td>{{ money(row.unit_cost) }}</td></tr></tbody></table></div><a-empty v-else description="该商品暂无已入库采购批次" />
    <a-pagination v-if="batches.data.value?.total > 10" v-model:current="batchPage" :total="batches.data.value.total" :page-size="10" :show-size-changer="false" />
  </QueryPanel></a-modal>
</template>
