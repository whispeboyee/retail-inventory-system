<script setup>
import { computed } from 'vue'
import { cents, lineTotal, money } from '../model.js'
import Icon from './Icon.vue'

const props = defineProps({ items: Array, products: Array, purchase: Boolean, disabled: Boolean })
const amountKey = computed(() => props.purchase ? 'unit_cost' : 'unit_price')
const name = code => props.products.find(row => row.product_code === code)

function add() { props.items.push({ product_code: undefined, quantity: 1, [amountKey.value]: props.purchase ? '' : undefined }) }
function select(item, code) {
  item.product_code = code
  const product = name(code)
  item[amountKey.value] = props.purchase
    ? (cents(product?.purchase_price) > 0n ? product.purchase_price : '')
    : product?.selling_price
}
function productOptions(item) {
  const chosen = new Set(props.items.filter(row => row !== item).map(row => row.product_code))
  return props.products.map(row => ({ label: `${row.product_name} · ${row.product_code}`, value: row.product_code, disabled: chosen.has(row.product_code) }))
}
</script>

<template>
  <div class="line-editor">
    <div class="line-header" aria-hidden="true"><span>商品</span><span>数量</span><span>{{ purchase ? '采购单价' : '标准售价' }}</span><span>小计</span><span></span></div>
    <a-empty v-if="!items.length" description="请添加商品" />
    <div v-for="(item, index) in items" :key="index" class="line-row">
      <div><label class="visually-hidden" :for="`${purchase ? 'purchase' : 'sale'}-item-${index}`">第 {{ index + 1 }} 行商品</label><a-select :id="`${purchase ? 'purchase' : 'sale'}-item-${index}`" :value="item.product_code" :options="productOptions(item)" option-filter-prop="label" placeholder="按商品名称或 SKU 搜索" show-search :disabled="disabled" @change="code => select(item, code)" /><small v-if="!purchase && name(item.product_code)" class="muted">可用库存 {{ name(item.product_code).stock_quantity }} {{ name(item.product_code).unit }}</small></div>
      <a-input-number v-model:value="item.quantity" :aria-label="`第 ${index + 1} 行数量`" :min="1" :max="2147483647" :disabled="disabled" />
      <a-input v-if="purchase" v-model:value="item.unit_cost" :aria-label="`第 ${index + 1} 行采购单价`" placeholder="请输入采购单价" inputmode="decimal" :disabled="disabled" />
      <span v-else class="numeric">{{ item.unit_price == null ? '—' : money(item.unit_price) }}</span>
      <strong class="numeric">{{ money(lineTotal([item], amountKey)) }}</strong>
      <a-button type="text" danger :disabled="disabled" :aria-label="`移除第 ${index + 1} 行商品`" @click="items.splice(index, 1)">移除</a-button>
    </div>
    <div class="line-footer"><a-button type="dashed" :disabled="disabled" @click="add"><Icon name="plus" /> 添加商品</a-button><span>合计 <strong class="numeric">{{ money(lineTotal(items, amountKey)) }}</strong></span></div>
  </div>
</template>
