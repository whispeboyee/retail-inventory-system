<script setup>
import DateFilters from '../components/DateFilters.vue'
import ListPages from '../components/ListPages.vue'
import QueryPanel from '../components/QueryPanel.vue'
import StatusTag from '../components/StatusTag.vue'
import { useList } from '../api.js'
import { displayTime } from '../model.js'

const { data, loading, error, draft, query, search, reset, paginate, refresh } = useList('/operations', { search: '', status: '', start_date: '', end_date: '' })
const columns = [['occurred_at', '操作时间'], ['employee_name', '经办人'], ['action', '动作'], ['source_no', '关联单号'], ['operation_id', '操作编号'], ['status', '结果'], ['message', '失败说明']].map(([key, title]) => ({ key, title, dataIndex: key }))
const link = id => id?.startsWith('PO') ? '/purchases' : id?.startsWith('SO') ? '/sales' : ''
</script>

<template>
  <div class="page-hero"><div><h1>操作记录</h1><p>核查采购、销售、退货和充值的经办人与办理结果。</p></div></div>
  <section class="panel"><form class="filters" @submit.prevent="search"><a-input v-model:value="draft.search" aria-label="搜索操作记录" placeholder="经办人、动作或关联编号" allow-clear /><a-select v-model:value="draft.status" aria-label="操作结果" :options="['', '处理中', '成功', '失败'].map(value => ({ value, label: value || '全部结果' }))" /><DateFilters :fields="draft" /><a-button html-type="submit" type="primary">查询</a-button><a-button @click="reset">重置</a-button></form>
    <div class="panel-body"><QueryPanel :loading="loading" :error="error" :empty="!data" @retry="refresh"><a-table :columns="columns" :data-source="data?.items || []" row-key="operation_id" :pagination="false" :scroll="{ x: 'max-content' }"><template #emptyText><a-empty description="未找到符合条件的操作记录" /></template><template #bodyCell="{ column, record }">
      <span v-if="column.key === 'occurred_at'">{{ displayTime(record.occurred_at) }}</span><StatusTag v-else-if="column.key === 'status'" :value="record.status" /><template v-else-if="column.key === 'source_no'">
        <span v-if="record.action === '销售开单' && record.status === '失败'">未生成销售单</span>
        <RouterLink v-else-if="record.action !== '会员充值' && link(record.source_no)" :to="{ path: link(record.source_no), query: { id: record.source_no } }">{{ record.source_no }}</RouterLink><span v-else>{{ record.source_no || '—' }}</span>
      </template><span v-else-if="column.key === 'message'">{{ record.message || '—' }}</span>
    </template></a-table><ListPages :data="data" :query="query" @change="paginate" /></QueryPanel></div>
  </section>
</template>
