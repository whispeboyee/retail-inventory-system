<script setup>
import {
  AppstoreOutlined, BarChartOutlined, CalendarOutlined, CarryOutOutlined, DatabaseOutlined, FileTextOutlined,
  HistoryOutlined, InboxOutlined, LogoutOutlined, MenuOutlined, PlusOutlined, ShoppingCartOutlined, ShopOutlined,
  TeamOutlined, WarningOutlined, WalletOutlined,
} from '@ant-design/icons-vue'

defineProps({ name: String })
const icons = {
  dashboard: AppstoreOutlined, cart: ShoppingCartOutlined, receipt: FileTextOutlined, truck: CarryOutOutlined,
  archive: DatabaseOutlined, box: InboxOutlined, chart: BarChartOutlined, team: TeamOutlined, history: HistoryOutlined,
  shop: ShopOutlined, plus: PlusOutlined, menu: MenuOutlined, exit: LogoutOutlined, calendar: CalendarOutlined,
  warning: WarningOutlined, wallet: WalletOutlined,
}
</script>

<template><component :is="icons[name]" aria-hidden="true" /></template>
