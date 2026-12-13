<script setup>
defineProps({ fields: Object })
</script>

<template>
  <label class="date-field"><span>开始日期</span><input v-model="fields.start_date" type="date" :max="fields.end_date || undefined" /></label>
  <label class="date-field"><span>结束日期</span><input v-model="fields.end_date" type="date" :min="fields.start_date || undefined" /></label>
</template>
