<script setup>
import { tone } from '../model.js'
defineProps({ value: String, label: String })
</script>

<template><a-tag :color="tone(value)">{{ label || value || '—' }}</a-tag></template>
