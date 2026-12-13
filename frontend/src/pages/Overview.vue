<script setup>
import Icon from '../components/Icon.vue'
import QueryPanel from '../components/QueryPanel.vue'
import StatusTag from '../components/StatusTag.vue'
import { request, useData, user } from '../api.js'
import { displayTime, money, saleStatus } from '../model.js'

const overview = useData(() => request('/overview'))
const { data, loading, error, refresh } = overview
</script>

<template>
  <div class="page-hero workbench-hero"><div><h1>经营概览</h1><p>{{ user.employee_name }}，查看门店今日交易与库存待办。</p></div><RouterLink class="button primary" to="/sales/new"><Icon name="plus" /> 新建销售单</RouterLink></div>
  <QueryPanel :loading="loading" :error="error" :empty="!data" @retry="refresh">
    <template v-if="data">
      <div class="stats-grid workbench-metrics">
        <div class="stat"><span class="stat-icon mint"><Icon name="wallet" /></span><span>今日净销售额</span><strong class="numeric">{{ money(data.net_sales) }}</strong><small>按实际发生期</small></div>
        <div class="stat"><span class="stat-icon blue"><Icon name="receipt" /></span><span>今日成交单</span><strong class="numeric">{{ data.sales_count }}</strong><small>按成交原单计数</small></div>
        <RouterLink class="stat" :to="{ path: '/purchases', query: { status: '待入库' } }"><span class="stat-icon apricot"><Icon name="truck" /></span><span>待入库采购</span><strong class="numeric">{{ data.purchase_count }}</strong><small>查看待办单据</small></RouterLink>
        <RouterLink class="stat" :to="{ path: '/inventory', query: { tab: 'alerts' } }"><span class="stat-icon rose"><Icon name="warning" /></span><span>库存预警</span><strong class="numeric">{{ data.alert_count }}</strong><small>缺货及库存偏低</small></RouterLink>
      </div>
      <div class="overview-grid">
        <section class="panel"><header class="panel-heading"><div><h2>近期销售</h2><p>按成交时间查看最新销售单</p></div><RouterLink to="/sales">查看销售记录</RouterLink></header>
          <div v-if="data.sales.length" class="overview-sales table-scroll"><table><thead><tr><th>销售单号</th><th>客户</th><th>金额</th><th>状态</th></tr></thead><tbody><tr v-for="sale in data.sales" :key="sale.sales_no"><td><RouterLink :to="{ path: '/sales', query: { id: sale.sales_no } }">{{ sale.sales_no }}</RouterLink><small>{{ displayTime(sale.sales_date) }}</small></td><td>{{ sale.customer_name }}</td><td class="numeric">{{ money(sale.total) }}</td><td><StatusTag :value="sale.status" :label="saleStatus(sale.status)" /></td></tr></tbody></table></div><a-empty v-else description="暂无销售记录" />
        </section>
        <section class="panel"><header class="panel-heading"><div><h2>库存预警</h2><p>在售商品库存与安全库存</p></div><RouterLink :to="{ path: '/inventory', query: { tab: 'alerts' } }">查看全部</RouterLink></header>
          <div v-if="data.alerts.length" class="alert-list"><RouterLink v-for="row in data.alerts" :key="row.product_code" :to="{ path: '/inventory', query: { tab: 'alerts', search: row.product_code } }"><span class="alert-icon" :class="{ critical: row.stock_status === '缺货' }"><Icon name="box" /></span><div><strong>{{ row.product_name }}</strong><small>{{ row.product_code }} · 安全库存 {{ row.safety_stock }}</small></div><div class="alert-quantity"><strong>{{ row.stock_quantity }} {{ row.unit }}</strong><StatusTag :value="row.stock_status" /></div></RouterLink></div><a-empty v-else description="当前没有库存预警" />
        </section>
      </div>
      <section class="panel spaced-top"><header class="panel-heading"><div><h2>近期采购</h2><p>查看采购单和入库状态</p></div><RouterLink to="/purchases">查看采购单</RouterLink></header>
        <div v-if="data.purchases.length" class="table-scroll"><table><thead><tr><th>采购单号</th><th>供应商</th><th>经办人</th><th>采购合计</th><th>状态</th></tr></thead><tbody><tr v-for="row in data.purchases" :key="row.purchase_no"><td><RouterLink :to="{ path: '/purchases', query: { id: row.purchase_no } }">{{ row.purchase_no }}</RouterLink></td><td>{{ row.supplier_name }}</td><td>{{ row.employee_name }}</td><td class="numeric">{{ money(row.total) }}</td><td><StatusTag :value="row.status" /></td></tr></tbody></table></div><a-empty v-else description="暂无采购单" />
      </section>
    </template>
  </QueryPanel>
</template>
