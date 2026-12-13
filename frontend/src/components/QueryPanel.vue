<script setup>
defineProps({ loading: Boolean, error: String, empty: Boolean })
defineEmits(['retry'])
</script>

<template>
  <a-alert v-if="error" type="error" :message="error" show-icon>
    <template #action><a-button size="small" @click="$emit('retry')">重新加载</a-button></template>
  </a-alert>
  <div v-else-if="loading && empty" class="loading-state" role="status"><a-spin /> 加载中</div>
  <a-spin v-else :spinning="loading"><slot /></a-spin>
</template>
