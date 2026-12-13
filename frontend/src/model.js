export const roleNames = { manager: '店长', buyer: '采购员', cashier: '收银员' }
export const staffRoles = ['buyer', 'cashier']
export const staffJobTitles = staffRoles.map(role => roleNames[role])
export const home = { manager: '/overview', buyer: '/purchases', cashier: '/sales/new' }
export const can = (user, ...roles) => !!user && roles.includes(user.role)

export const nav = [
  { title: '门店工作台', links: [
    { path: '/overview', title: '经营概览', icon: 'dashboard', roles: ['manager'] },
    { path: '/sales/new', title: '销售开单', icon: 'cart', roles: ['manager', 'cashier'] },
    { path: '/sales', title: '销售记录与退货', icon: 'receipt', roles: ['manager', 'cashier'] },
    { path: '/purchases', title: '采购管理', icon: 'truck', roles: ['manager', 'buyer'] },
  ] },
  { title: '商品与库存', links: [
    { path: '/records', title: '基础档案', icon: 'archive', roles: ['manager', 'buyer', 'cashier'] },
    { path: '/inventory', title: '库存管理', icon: 'box', roles: ['manager', 'buyer'] },
    { path: '/reports', title: '销售报表', icon: 'chart', roles: ['manager'] },
  ] },
  { title: '门店设置', links: [
    { path: '/accounts', title: '员工账号', icon: 'team', roles: ['manager'] },
    { path: '/operations', title: '操作记录', icon: 'history', roles: ['manager'] },
  ] },
]

export const catalog = {
  products: { label: '商品', fields: [
    ['product_code', 'SKU', 'code'], ['product_name', '商品名称', 'required'], ['category_code', '分类', 'categories'],
    ['supplier_code', '默认供应商', 'suppliers'], ['unit', '单位', 'required', '件'], ['selling_price', '标准售价', 'money', '0.00'],
    ['safety_stock', '安全库存', 'number', 5], ['status', '状态', ['在售', '停售'], '在售'],
    ['stock_quantity', '现存量', 'readonly'], ['purchase_price', '最近进价', 'readonly'],
  ] },
  categories: { label: '分类', fields: [['category_code', '分类编码', 'code'], ['category_name', '分类名称', 'required'], ['description', '说明', 'text']] },
  suppliers: { label: '供应商', fields: [['supplier_code', '供应商编码', 'code'], ['supplier_name', '名称', 'required'], ['contact_name', '联系人', 'text'], ['phone', '联系电话', 'text'], ['address', '地址', 'text']] },
  customers: { label: '客户', fields: [['customer_code', '客户编码', 'code'], ['customer_name', '名称', 'required'], ['phone', '联系电话', 'text'], ['member_level', '档案等级', ['普通', '银卡', '金卡'], '普通']] },
  employees: { label: '员工', fields: [['employee_code', '工号', 'code'], ['employee_name', '姓名', 'required'], ['job_title', '岗位名称', staffJobTitles], ['phone', '联系电话', 'text'], ['hire_date', '入职日期', 'date'], ['is_active', '在职', 'boolean', true]] },
}

export const purchaseStatuses = ['待入库', '已入库', '已取消']
export const saleStatuses = ['已完成', '部分退款', '已取消']
export const saleStatus = status => status === '已取消' ? '已全部退货' : status
export const tone = status => ({ 已完成: 'green', 已入库: 'green', 在售: 'green', 待入库: 'gold', 部分退款: 'gold', 缺货: 'red', 库存偏低: 'gold', 成功: 'green', 失败: 'red', 待核对: 'gold' })[status]

export function cents(value) {
  if (!/^-?\d+(\.\d{1,2})?$/.test(String(value))) return 0n
  const [whole, fraction = ''] = String(value).replace(/^-/, '').split('.')
  return (BigInt(whole) * 100n + BigInt(fraction.padEnd(2, '0'))) * (String(value).startsWith('-') ? -1n : 1n)
}
export function decimal(value) {
  const amount = BigInt(value)
  const digits = String(amount < 0n ? -amount : amount).padStart(3, '0')
  return `${amount < 0n ? '-' : ''}${digits.slice(0, -2)}.${digits.slice(-2)}`
}
export function money(value) {
  if (value == null) return '待核对'
  const [whole, fraction] = decimal(cents(value)).split('.')
  return `¥${whole.replace(/\B(?=(\d{3})+(?!\d))/g, ',')}.${fraction}`
}
export const validPrice = value => /^\d{1,8}(\.\d{1,2})?$/.test(String(value ?? ''))
export const quantity = value => Number.isInteger(value) && value > 0 && value <= 2147483647
export const lineTotal = (items, key) => decimal(items.reduce((total, item) => total + BigInt(Number.isSafeInteger(item.quantity) ? item.quantity : 0) * BigInt(cents(item[key])), 0n))
export const remaining = item => item.quantity - item.refunded_quantity
export const discountedPrice = (value, rate) => decimal((cents(value) * BigInt(rate) + 5000n) / 10000n)
export const discountText = rate => rate == null ? '—' : (rate === 10000 ? '不打折' : (rate / 1000) + ' 折')
export const paymentText = method => method === 'balance' ? '余额支付' : '线下收款'

const storeTime = new Intl.DateTimeFormat('sv-SE', {
  timeZone: 'Asia/Shanghai', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit',
})
export const storeNow = () => storeTime.format(new Date()).replace(' ', 'T')
export const displayTime = value => value?.slice(0, 19).replace('T', ' ') || '—'
export const today = () => storeNow().slice(0, 10)
export const requestId = () => globalThis.crypto.randomUUID?.() || Array.from(globalThis.crypto.getRandomValues(new Uint8Array(16)), byte => byte.toString(16).padStart(2, '0')).join('')
