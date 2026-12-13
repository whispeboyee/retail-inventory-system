<script setup>
defineProps({ data: Object, query: Object })
defineEmits(['change'])
</script>

<template>
  <div v-if="data?.total" class="pagination"><span>共 {{ data.total }} 条</span><a-pagination :current="query.page" :page-size="query.size" :total="data.total" :page-size-options="['10', '20', '50']" show-size-changer @change="(page, size) => $emit('change', page, size)" /></div>
</template>
