<script setup>
defineProps({ operation: Object })
</script>

<template>
  <div v-if="operation.pending.value || operation.error.value || operation.result.value" class="operation-notice" aria-live="polite">
    <a-alert v-if="operation.error.value" type="error" show-icon :message="operation.error.value" />
    <a-alert v-if="operation.pending.value" type="warning" show-icon :message="`${operation.pending.value.label} · ${operation.pending.value.body.operation_id}`">
      <template #description><div class="actions"><a-button size="small" :disabled="operation.busy.value" @click="operation.lookup">查询结果</a-button><a-button size="small" :disabled="operation.busy.value" @click="operation.retry">按原编号重试</a-button></div></template>
    </a-alert>
    <a-alert v-if="operation.result.value" type="success" show-icon :message="`${operation.result.value.label}成功`">
      <template #description><slot :result="operation.result.value.result" /></template>
    </a-alert>
  </div>
</template>
