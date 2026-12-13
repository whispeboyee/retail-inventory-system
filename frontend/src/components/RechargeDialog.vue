<script setup>
import { computed, ref, watch } from 'vue'
import OperationNotice from './OperationNotice.vue'
import { pathId, useOperation } from '../api.js'
import { cents, money } from '../model.js'

const props = defineProps({ open: Boolean, customer: Object })
const emit = defineEmits(['update:open', 'completed'])
const amount = ref('')
const invalid = ref('')
const operation = useOperation('recharge', completed => emit('completed', completed.result))
const target = computed(() => operation.pending.value
  ? decodeURIComponent(operation.pending.value.path.split('/')[2])
  : props.customer?.customer_code)
const title = computed(() => target.value === props.customer?.customer_code
  ? props.customer?.customer_name : target.value)

watch(() => props.open, open => { if (open) { amount.value = ''; invalid.value = '' } })

function submit() {
  if (!target.value || operation.busy.value || operation.pending.value || operation.result.value) return
  const value = amount.value.trim()
  if (!/^\d{1,22}(\.\d{1,2})?$/.test(value) || cents(value) <= 0n) {
    invalid.value = '请输入大于零的金额，最多两位小数。'
    return
  }
  invalid.value = ''
  operation.start('/customers/' + pathId(target.value) + '/recharges', { amount: value }, '会员充值')
}

function close() {
  if (operation.busy.value) return
  operation.result.value = null
  operation.error.value = ''
  emit('update:open', false)
}
</script>

<template>
  <a-button v-if="!open && operation.pending.value" class="spaced" @click="emit('update:open', true)">核对待确认充值</a-button>
  <a-modal :open="open" title="会员充值" :mask-closable="false" @cancel="close">
    <OperationNotice :operation="operation"><template #default="{ result }">
      充值编号 {{ result.operation_id }} · 充值 {{ money(result.amount) }} · 入账后余额 {{ money(result.balance_after) }}
    </template></OperationNotice>
    <template v-if="!operation.pending.value && !operation.result.value && target">
      <p>{{ title }} · 卡内余额 {{ money(customer?.balance) }}</p>
      <p>收到线下款项后，确认充值入账。</p>
      <a-alert v-if="invalid" class="spaced" type="error" show-icon :message="invalid" />
      <form class="record-form" @submit.prevent="submit">
        <label><span>充值金额</span><a-input v-model:value="amount" inputmode="decimal" maxlength="25" placeholder="输入金额（元）" :disabled="operation.busy.value" /></label>
      </form>
    </template>
    <template #footer>
      <a-button :disabled="operation.busy.value" @click="close">{{ operation.result.value ? '完成' : '关闭' }}</a-button>
      <a-button v-if="target && !operation.pending.value && !operation.result.value" type="primary" :loading="operation.busy.value" @click="submit">确认收款并充值</a-button>
    </template>
  </a-modal>
</template>
