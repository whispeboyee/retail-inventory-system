<script setup>
import { reactive, ref, watch } from 'vue'
import QueryPanel from './QueryPanel.vue'
import { pathId, request, useData } from '../api.js'
import { discountText } from '../model.js'

const levels = useData(() => request('/member-levels'))
const form = reactive({})
const busy = ref('')
const error = ref('')
const message = ref('')
watch(levels.data, rows => {
  for (const row of rows || []) form[row.member_level] = String(row.discount_bps / 1000)
})

async function save(level) {
  if (busy.value) return
  error.value = message.value = ''
  const value = form[level].trim()
  const [whole, fraction = ''] = value.split('.')
  const rate = Number(whole) * 1000 + Number(fraction.padEnd(3, '0'))
  if (!/^\d{1,2}(\.\d{1,3})?$/.test(value) || rate < 1 || rate > 10000) {
    error.value = '折扣须在 0.001 到 10 折之间，最多三位小数。'
    return
  }
  busy.value = level
  try {
    const saved = await request('/member-levels/' + pathId(level), { method: 'PATCH', body: { discount_bps: rate } })
    const current = levels.data.value.find(row => row.member_level === level)
    current.discount_bps = saved.discount_bps
    form[level] = String(saved.discount_bps / 1000)
    message.value = level + '折扣已保存。'
  } catch (cause) { error.value = cause.message } finally { busy.value = '' }
}
</script>

<template>
  <div class="panel-body">
    <p>折扣适用于使用会员卡余额全额支付的订单。</p>
    <a-alert v-if="error || message" class="spaced" :type="error ? 'error' : 'success'" :message="error || message" show-icon />
    <QueryPanel :loading="levels.loading.value" :error="levels.error.value" :empty="!levels.data.value" @retry="levels.refresh">
      <div class="table-scroll"><table>
        <thead><tr><th>会员等级</th><th>当前折扣</th><th>修改折扣</th></tr></thead>
        <tbody>
          <tr v-for="row in levels.data.value" :key="row.member_level">
            <th scope="row">{{ row.member_level }}</th><td>{{ discountText(row.discount_bps) }}</td>
            <td><form class="actions" @submit.prevent="save(row.member_level)">
              <a-input v-model:value="form[row.member_level]" :aria-label="row.member_level + '折扣'" :disabled="!!busy" inputmode="decimal" maxlength="6" style="width: 8rem" addon-after="折" />
              <a-button html-type="submit" :aria-label="'保存' + row.member_level + '折扣'" :loading="busy === row.member_level" :disabled="!!busy && busy !== row.member_level">保存</a-button>
            </form></td>
          </tr>
        </tbody>
      </table></div>
    </QueryPanel>
  </div>
</template>
