<script setup>
import { computed, ref } from 'vue'
import DateFilters from '../components/DateFilters.vue'
import Icon from '../components/Icon.vue'
import ListPages from '../components/ListPages.vue'
import QueryPanel from '../components/QueryPanel.vue'
import SalesTrend from '../components/SalesTrend.vue'
import { demo, useList } from '../api.js'
import { displayTime, money, today } from '../model.js'

const end = today()
const { data, loading, error, draft, query, search, reset, paginate, refresh } = useList('/reports', { basis: 'period', start_date: `${end.slice(0, 7)}-01`, end_date: end })
const formError = ref('')
const period = computed(() => query.basis === 'period')
const columns = computed(() => [[ 'event_time', period.value ? '业务发生时间' : '原销售时间'], ['sales_no', '销售单号'], ['product_name', '商品'], ['event_type', '类型'], ['quantity_change', '数量'], ['sales_amount', '净销售额'], ['gross_profit', '毛利']].map(([key, title]) => ({ key, title, dataIndex: key })))
function apply() {
  if (!draft.start_date || !draft.end_date || draft.start_date > draft.end_date) { formError.value = '请选择有效的开始和结束日期。'; return }
  formError.value = ''
  search()
}
</script>

<template>
  <div class="page-hero"><div><h1>销售报表</h1><p>按门店日期核对净销售额、毛利与订单数。</p></div></div>
  <SalesTrend v-if="!demo" />
  <section class="panel spaced"><form class="filters" @submit.prevent="apply"><a-select v-model:value="draft.basis" aria-label="统计口径" :options="[{ value: 'period', label: '发生期口径' }, { value: 'order', label: '原单净额口径' }]" /><DateFilters :fields="draft" /><a-button html-type="submit" type="primary">查询报表</a-button><a-button @click="formError = ''; reset()">重置</a-button></form></section>
  <a-alert v-if="formError" class="spaced" type="error" :message="formError" show-icon />
  <QueryPanel :loading="loading" :error="error" :empty="!data" @retry="refresh">
    <template v-if="data">
      <div class="stats-grid three"><div class="stat"><span class="stat-icon blue"><Icon name="receipt" /></span><span>订单数</span><strong class="numeric">{{ data.order_count }}</strong></div><div class="stat"><span class="stat-icon mint"><Icon name="wallet" /></span><span>净销售额</span><strong class="numeric">{{ money(data.total_sales) }}</strong></div><div class="stat"><span class="stat-icon apricot"><Icon name="chart" /></span><span>毛利</span><strong class="numeric">{{ money(data.gross_profit) }}</strong></div></div>
      <a-alert v-if="data.anomaly_count" class="spaced" type="warning" show-icon :message="`${data.anomaly_count} 条明细的批次成本待核对，销售额已纳入汇总。`">
        <template #action><RouterLink :to="{ path: '/inventory', query: { tab: 'reconciliation' } }">查看库存对账</RouterLink></template>
      </a-alert>
      <section class="panel"><header class="panel-heading"><div><h2>{{ period ? '销售及退货事件' : '原单净额明细' }}</h2><p>{{ query.start_date }} 至 {{ query.end_date }}（含首尾） · {{ period ? '销售与退货按各自发生日期。订单数为区间内发生成交的去重原单。' : '按原成交日期筛选，以累计已退数量重算。订单数为仍有净销量的去重原单。' }}</p></div></header>
        <div class="panel-body"><a-table :columns="columns" :data-source="data.items" :row-key="(row, index) => row.event_id || `${row.sales_no}-${row.product_code}-${row.event_time}-${index}`" :pagination="false" :scroll="{ x: 'max-content' }"><template #emptyText><a-empty description="所选日期范围内暂无交易明细" /></template>
          <template #bodyCell="{ column, record }"><span v-if="column.key === 'event_time'">{{ displayTime(record.event_time) }}</span><RouterLink v-else-if="column.key === 'sales_no'" :to="{ path: '/sales', query: { id: record.sales_no } }">{{ record.sales_no }}</RouterLink><span v-else-if="['gross_profit', 'sales_amount'].includes(column.key)" class="numeric" :class="{ negative: Number(record[column.key]) < 0 }">{{ money(record[column.key]) }}</span></template>
        </a-table><ListPages :data="data" :query="query" @change="paginate" /></div>
      </section>
    </template>
  </QueryPanel>
</template>
