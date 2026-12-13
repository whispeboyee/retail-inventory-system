<script setup>
import { computed, ref } from 'vue'
import LineEditor from '../components/LineEditor.vue'
import RechargeDialog from '../components/RechargeDialog.vue'
import OperationNotice from '../components/OperationNotice.vue'
import QueryPanel from '../components/QueryPanel.vue'
import { demo, options, request, useData, useOperation, user } from '../api.js'
import { cents, decimal, discountedPrice, discountText, lineTotal, money, paymentText, quantity } from '../model.js'

const blank = () => ({ product_code: undefined, quantity: 1, unit_price: undefined })
const items = ref([blank()])
const customer = ref(undefined)
const phone = ref('')
const member = ref(null)
const payment = ref('offline')
const rechargeOpen = ref(false)
const lookupError = ref('')
const lookupBusy = ref(false)
let lookupSequence = 0
const confirm = ref(false)
const error = ref('')
const picked = useData(async () => {
  const [products, customers] = await Promise.all([options('/products', { status: '在售' }), demo ? options('/customers') : []])
  return { products, customers: customers.map(row => ({ value: row.customer_code, label: `${row.customer_name} · ${row.customer_code}` })) }
})
const operation = useOperation('sale', async () => {
  items.value = [blank()]
  customer.value = undefined
  clearMember()
  await picked.refresh()
})
if (operation.pending.value) {
  items.value = operation.pending.value.body.items.map(item => ({ ...item }))
  customer.value = operation.pending.value.body.customer_code || undefined
}
const blocked = computed(() => operation.busy.value || !!operation.pending.value)
const selectedCustomer = computed(() => demo
  ? picked.data.value?.customers.find(row => row.value === customer.value)?.label || '散客'
  : member.value ? member.value.customer_name + ' · ' + member.value.member_level : '散客')
const applyingBalance = computed(() => !demo && payment.value === 'balance' && !!member.value)
const checkoutItems = computed(() => items.value.map(row => ({
  ...row, finalPrice: applyingBalance.value ? discountedPrice(row.unit_price, member.value.discount_bps) : row.unit_price,
})))
const regularTotal = computed(() => lineTotal(items.value, 'unit_price'))
const total = computed(() => lineTotal(checkoutItems.value, 'finalPrice'))
const savings = computed(() => decimal(cents(regularTotal.value) - cents(total.value)))
const insufficient = computed(() => applyingBalance.value && cents(member.value.balance) < cents(total.value))

function changePhone(value) {
  phone.value = value
  lookupSequence += 1
  lookupBusy.value = false
  lookupError.value = ''
  member.value = null
  payment.value = 'offline'
  error.value = ''
}

function clearMember() { changePhone('') }

async function findMember() {
  if (demo || blocked.value || lookupBusy.value) return
  lookupError.value = ''
  error.value = ''
  if (!phone.value.trim()) {
    lookupError.value = '请输入客户手机号。'
    return
  }
  const run = ++lookupSequence
  lookupBusy.value = true
  try {
    const found = await request('/customers/lookup', { method: 'POST', body: { phone: phone.value } })
    if (run === lookupSequence) {
      if (member.value?.customer_code !== found.customer_code) payment.value = 'offline'
      member.value = found
    }
  } catch (cause) {
    if (run === lookupSequence) {
      member.value = null
      payment.value = 'offline'
      lookupError.value = cause.message
    }
  } finally {
    if (run === lookupSequence) lookupBusy.value = false
  }
}

function afterRecharge(receipt) {
  if (member.value?.customer_code === receipt.customer_code) findMember()
}
const productFor = code => picked.data.value?.products.find(row => row.product_code === code)

function review() {
  error.value = ''
  if (blocked.value || lookupBusy.value) return
  if (!demo && phone.value.trim() && !member.value) {
    error.value = '请先查询并确认客户，或清除手机号按散客开单。'
    return
  }
  if (insufficient.value) {
    error.value = '卡内余额不足，请充值或改用线下收款。'
    return
  }
  if (!items.value.length || items.value.some(row => !row.product_code || !quantity(row.quantity))) { error.value = '请为每一行选择商品并填写正整数数量。'; return }
  for (const item of items.value) {
    const product = productFor(item.product_code)
    if (!product) { error.value = `${item.product_code} 当前不可销售。`; return }
    if (item.quantity > product.stock_quantity) { error.value = `${product.product_name} 库存不足，现存 ${product.stock_quantity} ${product.unit}。`; return }
    if (item.unit_price !== product.selling_price) { error.value = `${product.product_name} 的标准售价已变动，请更新商品与库存。`; return }
  }
  confirm.value = true
}

async function refreshPrices() {
  await picked.refresh()
  if (!picked.data.value) return
  for (const item of items.value) {
    const product = productFor(item.product_code)
    if (product) item.unit_price = product.selling_price
  }
}

async function submit() {
  if (blocked.value) return
  confirm.value = false
  const body = { customer_code: (demo ? customer.value : member.value?.customer_code) || null, items: items.value }
  if (!demo) {
    body.payment_method = payment.value
    body.expected_total = total.value
    if (applyingBalance.value) {
      body.member_level = member.value.member_level
      body.discount_bps = member.value.discount_bps
    }
  }
  await operation.start('/sales', body, '销售开单')
}
</script>

<template>
  <div class="page-hero workbench-hero"><div><h1>销售开单</h1><p>{{ demo ? '按门店标准售价开单，成交后按批次顺序扣减库存。' : '线下收款按标准售价结算，会员余额支付享等级优惠。' }}</p></div><RouterLink class="button" to="/sales">查看销售记录</RouterLink></div>
  <OperationNotice :operation="operation"><template #default="{ result }"><RouterLink :to="{ path: '/sales', query: { id: result.sales_no || result.source_no } }">查看 {{ result.sales_no || result.source_no }}</RouterLink><span v-if="result.total != null"> · 成交金额 {{ money(result.total) }}</span></template></OperationNotice>
  <RechargeDialog v-if="!demo" v-model:open="rechargeOpen" :customer="member" @completed="afterRecharge" />
  <a-alert v-if="error" class="spaced" type="error" :message="error" show-icon />
  <div class="sale-layout">
    <section class="panel"><header class="panel-heading"><div><h2>销售明细</h2><p>选择商品并核对可用库存</p></div><a-button :disabled="blocked" :loading="picked.loading.value" @click="refreshPrices">更新商品与库存</a-button></header>
      <div class="panel-body"><QueryPanel :loading="picked.loading.value" :error="picked.error.value" :empty="!picked.data.value" @retry="picked.refresh"><LineEditor v-if="picked.data.value" :items="items" :products="picked.data.value.products" :disabled="blocked" /></QueryPanel></div>
    </section>
    <section class="panel checkout"><header class="panel-heading"><div><h2>结算信息</h2><p v-if="demo">货款由门店线下收取</p></div></header>
      <div class="panel-body record-form">
        <label><span>经办人</span><span class="field-value">{{ user.employee_name }}</span></label>
        <label v-if="demo"><span>客户</span><a-select v-model:value="customer" :options="picked.data.value?.customers || []" aria-label="客户" allow-clear show-search option-filter-prop="label" placeholder="散客（可留空）" :disabled="blocked || !picked.data.value" /></label>
        <template v-else>
          <form class="record-form" @submit.prevent="findMember">
            <label><span>客户手机号</span><a-input :value="phone" @update:value="changePhone" aria-label="客户手机号" type="tel" maxlength="30" placeholder="留空为散客" :disabled="blocked" allow-clear /></label>
            <a-button html-type="submit" :loading="lookupBusy" :disabled="blocked">查询客户</a-button>
          </form>
          <a-alert v-if="lookupError" type="warning" :message="lookupError" show-icon />
          <div v-if="member" class="member-checkout">
            <strong>{{ selectedCustomer }}</strong>
            <div>卡内余额 <strong class="numeric">{{ money(member.balance) }}</strong></div>
            <div>余额支付 {{ discountText(member.discount_bps) }}</div>
            <a-button type="link" class="table-link" :disabled="blocked || lookupBusy" @click="rechargeOpen = true">会员充值</a-button>
          </div>
          <fieldset class="payment-options" :disabled="blocked || lookupBusy">
            <legend>支付方式</legend>
            <label><input v-model="payment" type="radio" name="sale-payment" value="offline" /><span>线下收款（原价）</span></label>
            <label><input v-model="payment" type="radio" name="sale-payment" value="balance" :disabled="!member" /><span>全额余额支付</span></label>
          </fieldset>
          <dl class="checkout-breakdown"><div><dt>原价合计</dt><dd>{{ money(regularTotal) }}</dd></div><div><dt>优惠金额</dt><dd>{{ money(savings) }}</dd></div></dl>
          <a-alert v-if="insufficient" type="warning" message="余额不足，请先充值或切换为线下收款。" show-icon />
        </template>
        <div class="checkout-total"><span>{{ demo ? '成交合计' : '实付金额' }}</span><strong class="numeric">{{ money(operation.pending.value?.body.expected_total ?? total) }}</strong></div>
        <a-button type="primary" size="large" block :disabled="blocked || lookupBusy || insufficient || !picked.data.value" @click="review">核对并提交</a-button>
      </div>
    </section>
  </div>
  <a-modal v-model:open="confirm" title="确认销售并扣减库存" ok-text="确认成交" @ok="submit">
    <p>{{ selectedCustomer }} · 经办 {{ user.employee_name }}<template v-if="!demo"> · {{ paymentText(payment) }}</template></p>
    <ul class="detail-list"><li v-for="item in checkoutItems" :key="item.product_code">{{ productFor(item.product_code)?.product_name }} × {{ item.quantity }} · {{ money(lineTotal([item], 'finalPrice')) }}</li></ul>
    <p v-if="!demo">原价 {{ money(regularTotal) }} · 优惠 {{ money(savings) }}</p>
    <p>{{ demo ? '成交合计' : '实付金额' }} <strong>{{ money(total) }}</strong></p>
  </a-modal>
</template>

<style scoped>
.member-checkout { display: grid; gap: .35rem; padding: .8rem; border-radius: 8px; background: #edf6f2; }
.member-checkout button { justify-self: start; }
.payment-options { min-width: 0; margin: 0; padding: 0; border: 0; }
.payment-options legend { margin-bottom: .4rem; font-size: inherit; }
.payment-options label { display: flex; align-items: center; gap: .45rem; padding: .25rem 0; }
.payment-options input { accent-color: #19583f; }
.payment-options input:disabled + span { opacity: .55; }
.checkout-breakdown { margin: 0; display: grid; gap: .35rem; }
.checkout-breakdown div { display: flex; justify-content: space-between; gap: 1rem; }
.checkout-breakdown dd { margin: 0; font-variant-numeric: tabular-nums; }
</style>
