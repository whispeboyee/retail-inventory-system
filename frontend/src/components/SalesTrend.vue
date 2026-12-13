<script setup>
import { computed, ref, watch } from 'vue'
import { request, useData } from '../api.js'
import { money } from '../model.js'
import QueryPanel from './QueryPanel.vue'

const ranges = [['7d', '近一周'], ['1m', '近一个月'], ['3m', '近三个月'], ['6m', '近半年'], ['1y', '近一年']]
const units = { day: '日', week: '周', month: '月' }
const salesColor = '#21684d'
const profitColor = '#a45908'
const axisMoney = new Intl.NumberFormat('zh-CN', { notation: 'compact', maximumFractionDigits: 2 })
const range = ref('7d')
const { data, error, loading, refresh } = useData(() => request('/reports/trend', { query: { range: range.value } }), [range])
const trend = computed(() => data.value?.range === range.value ? data.value : null)
const canvas = ref(null)
const active = ref(null)
const showingTable = ref(false)
const selected = computed(() => trend.value?.buckets[active.value])
let layout

function bucketDate(bucket) {
  return bucket.start_date === bucket.end_date ? bucket.start_date : `${bucket.start_date} 至 ${bucket.end_date}`
}

function chooseRange(value) {
  if (range.value !== value) {
    active.value = null
    range.value = value
  }
}

function axis(values) {
  const low = Math.min(0, ...values)
  const high = Math.max(0, ...values)
  const desired = (high - low || 1) / 4
  const magnitude = 10 ** Math.floor(Math.log10(desired))
  const step = ([1, 2, 2.5, 5, 10].find(value => value >= desired / magnitude) || 10) * magnitude
  const bottom = Math.floor(low / step)
  return { bottom, top: Math.max(bottom + 1, Math.ceil(high / step)), step }
}

function draw() {
  const surface = canvas.value
  const report = trend.value
  if (!surface || !report) return
  const { width, height } = surface.getBoundingClientRect()
  if (width < 100 || height < 100) return
  const ratio = Math.min(window.devicePixelRatio || 1, 3)
  surface.width = Math.round(width * ratio)
  surface.height = Math.round(height * ratio)
  const ctx = surface.getContext('2d')
  if (!ctx) return
  ctx.scale(ratio, ratio)
  ctx.font = '12px system-ui, sans-serif'

  const buckets = report.buckets
  const sales = buckets.map(row => Number(row.total_sales))
  const profit = buckets.map(row => row.gross_profit == null ? null : Number(row.gross_profit))
  const { bottom, top, step } = axis([...sales, ...profit.filter(value => value != null)])
  const tickText = tick => axisMoney.format(Number((tick * step).toPrecision(10)))
  const ticks = Array.from({ length: top - bottom + 1 }, (_, idx) => idx + bottom)
  const left = Math.ceil(Math.max(...ticks.map(tick => ctx.measureText(tickText(tick)).width))) + 13
  const right = width - 6
  const chartTop = 16
  const chartBottom = height - 31
  const unit = (right - left) / buckets.length
  layout = { left, right, unit }
  const x = index => left + (index + 0.5) * unit
  const y = value => chartBottom - (value / step - bottom) / (top - bottom) * (chartBottom - chartTop)
  const zero = y(0)

  if (selected.value) {
    ctx.fillStyle = '#eef5ee'
    ctx.fillRect(left + active.value * unit, chartTop, unit, chartBottom - chartTop)
  }
  ctx.fillStyle = '#51665d'
  ctx.textBaseline = 'middle'
  ctx.textAlign = 'right'
  for (const tick of ticks) {
    const row = y(tick * step)
    ctx.strokeStyle = tick === 0 ? '#7c9285' : '#e4ece6'
    ctx.beginPath()
    ctx.moveTo(left, row)
    ctx.lineTo(right, row)
    ctx.stroke()
    ctx.fillText(tickText(tick), left - 8, row)
  }

  const barWidth = Math.min(34, unit * 0.62)
  ctx.fillStyle = salesColor
  for (const [index, value] of sales.entries()) {
    const point = y(value)
    ctx.fillRect(x(index) - barWidth / 2, Math.min(zero, point), barWidth, Math.abs(point - zero))
  }

  ctx.strokeStyle = profitColor
  ctx.lineWidth = 2.5
  ctx.lineJoin = 'round'
  ctx.beginPath()
  let adjacent = false
  for (const [index, value] of profit.entries()) {
    if (value == null) {
      adjacent = false
      continue
    }
    if (adjacent) ctx.lineTo(x(index), y(value))
    else ctx.moveTo(x(index), y(value))
    adjacent = true
  }
  ctx.stroke()
  ctx.fillStyle = profitColor
  for (const [index, value] of profit.entries()) {
    if (value == null) continue
    ctx.beginPath()
    ctx.arc(x(index), y(value), unit < 16 ? 2 : 3, 0, Math.PI * 2)
    ctx.fill()
  }

  ctx.fillStyle = '#51665d'
  ctx.textAlign = 'center'
  const labels = Math.min(buckets.length, Math.max(2, Math.floor((right - left) / 58)))
  for (let tick = 0; tick < labels; tick++) {
    const index = Math.round(tick * (buckets.length - 1) / Math.max(1, labels - 1))
    const bucket = buckets[index]
    const label = report.granularity === 'month' ? bucket.start_date.slice(0, 7) : bucket.start_date.slice(5)
    const halfLabel = ctx.measureText(label).width / 2
    ctx.fillText(label, Math.max(halfLabel, Math.min(width - halfLabel, x(index))), height - 12)
  }
}

function inspect(event) {
  if (!layout || !trend.value) return
  const position = event.clientX - event.currentTarget.getBoundingClientRect().left
  active.value = position >= layout.left && position < layout.right ? Math.floor((position - layout.left) / layout.unit) : null
}

watch(canvas, (surface, _, onCleanup) => {
  if (!surface) return
  const observer = new ResizeObserver(draw)
  observer.observe(surface)
  draw()
  onCleanup(() => observer.disconnect())
}, { flush: 'post' })
watch([trend, active], draw, { flush: 'post' })
</script>

<template>
  <section class="panel spaced sales-trend" aria-labelledby="trend-title">
    <header class="panel-heading trend-heading">
      <div><h2 id="trend-title">销售与毛利趋势</h2><p>发生期口径 · 退款按实际退款日冲减</p></div>
      <div class="trend-ranges" role="group" aria-label="趋势区间">
        <a-button v-for="[value, label] in ranges" :key="value" :type="range === value ? 'primary' : 'default'"
          :aria-pressed="range === value" @click="chooseRange(value)">{{ label }}</a-button>
      </div>
    </header>
    <div class="panel-body">
      <QueryPanel :loading="loading" :error="error" :empty="!trend" @retry="refresh">
        <template v-if="trend">
          <div class="trend-totals">
            <div><span><i class="sales-marker"></i>净销售额</span><strong class="numeric">{{ money(trend.total_sales) }}</strong></div>
            <div><span><i class="profit-marker"></i>毛利</span><strong class="numeric">{{ money(trend.gross_profit) }}</strong></div>
          </div>
          <p class="trend-period">{{ trend.start_date }} 至 {{ trend.end_date }} · 按{{ units[trend.granularity] }}汇总 · 单位：元</p>
          <a-alert v-if="trend.anomaly_count" type="warning" show-icon class="trend-warning"
            :message="`${trend.anomaly_count} 条明细的成本待核对，折线跳过受影响的区间。`" />
          <canvas ref="canvas" class="trend-canvas" aria-hidden="true"
            @pointermove="inspect" @click="inspect" @pointerleave="$event.pointerType === 'mouse' && (active = null)"></canvas>
          <div class="trend-inspection" aria-hidden="true">
            <template v-if="selected"><strong>{{ bucketDate(selected) }}</strong><span>净销售额 {{ money(selected.total_sales) }}</span><span>毛利 {{ money(selected.gross_profit) }}</span></template>
            <span v-else>{{ trend.event_count ? '移动指针或点按图表查看分段金额' : '这段时间没有销售或退货' }}</span>
          </div>
          <div class="trend-actions"><a-button type="link" :aria-expanded="showingTable" aria-controls="trend-table"
            @click="showingTable = !showingTable">{{ showingTable ? '收起数据表' : '查看数据表' }}</a-button></div>
          <div v-show="showingTable" id="trend-table" class="table-scroll">
            <table>
              <thead><tr><th scope="col">日期</th><th scope="col">净销售额</th><th scope="col">毛利</th></tr></thead>
              <tbody><tr v-for="bucket in trend.buckets" :key="bucket.start_date">
                <th scope="row">{{ bucketDate(bucket) }}</th><td class="numeric">{{ money(bucket.total_sales) }}</td><td class="numeric">{{ money(bucket.gross_profit) }}</td>
              </tr></tbody>
            </table>
          </div>
        </template>
      </QueryPanel>
    </div>
  </section>
</template>

<style scoped>
.trend-ranges { display: flex; flex-wrap: wrap; gap: 6px; }
.trend-totals { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; }
.trend-totals > div { padding: 12px 14px; border: 1px solid #dfece3; border-radius: 9px; background: #f1f7f2; }
.trend-totals > div + div { background: #fcf6ea; border-color: #f0e5d3; }
.trend-totals span { display: flex; gap: 8px; align-items: center; color: #465c51; font-size: .875rem; }
.trend-totals strong { display: block; margin-top: 3px; font-size: clamp(1rem, 3vw, 1.6rem); overflow-wrap: anywhere; }
.sales-marker { width: 9px; height: 9px; border-radius: 2px; background: #21684d; }
.profit-marker { width: 12px; height: 3px; border-radius: 2px; background: #a45908; }
.trend-period { margin: 11px 0 5px; font-size: .85rem; color: #51665d; }
.trend-warning { margin-bottom: 8px; }
.trend-canvas { display: block; width: 100%; height: 252px; }
.trend-inspection { min-height: 36px; padding: 8px 10px; color: #51665d; background: #f3f6f3; border-radius: 8px; display: flex; align-items: center; gap: 4px 16px; flex-wrap: wrap; font-size: .875rem; }
.trend-actions { display: flex; justify-content: flex-end; }
.trend-actions .ant-btn { padding-right: 0; }
.table-scroll th[scope="row"] { font-weight: 500; }
@media (max-width: 900px) {
  .trend-heading { align-items: flex-start; flex-direction: column; }
}
@media (max-width: 520px) {
  .trend-canvas { height: 220px; }
  .trend-ranges .ant-btn { padding-inline: 9px; }
  .trend-totals > div { padding-inline: 10px; }
}
</style>
