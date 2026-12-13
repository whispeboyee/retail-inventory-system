import { catalog, cents, decimal, discountedPrice, lineTotal, quantity, remaining, staffJobTitles, staffRoles, storeNow, today, validPrice } from './model.js'

const employees = [
  { employee_code: 'EMP001', employee_name: '陈晓宁', job_title: '店长', is_active: true },
  { employee_code: 'EMP002', employee_name: '吴悦', job_title: '采购员', is_active: true },
  { employee_code: 'EMP003', employee_name: '周晨', job_title: '收银员', is_active: true },
]
const passwordScheme = 'pbkdf2:sha256:600000'
const accounts = [{
  employee_code: 'EMP001', username: 'admin123', role: 'manager', is_enabled: true,
  password_hash: 'pbkdf2:sha256:600000$ea77c0af2e41247c3a02eb57$30b2d49c8b9ad80ce69973c2af348c9ee6653bb7eea7936cf8fd137ce9b0c769',
}]
const categories = [
  { category_code: 'CAT01', category_name: '饮料' }, { category_code: 'CAT02', category_name: '零食' },
  { category_code: 'CAT03', category_name: '日用品' }, { category_code: 'CAT04', category_name: '乳制品' },
]
const suppliers = [
  { supplier_code: 'SUP01', supplier_name: '华联食品配送', contact_name: '杨经理', phone: '000-0000-001' },
  { supplier_code: 'SUP02', supplier_name: '青禾商贸', contact_name: '李经理', phone: '000-0000-002' },
]
const customers = [{ customer_code: 'CUS001', customer_name: '王女士', phone: '19900000001', member_level: '金卡', balance: '0.00' }]
const levels = [['普通', 9500], ['银卡', 9000], ['金卡', 8500]].map(([member_level, discount_bps]) => ({ member_level, discount_bps }))
const products = [
  ['P001', '青柠苏打水', 'CAT01', '瓶', '3.00', 8], ['P002', '海盐苏打饼干', 'CAT02', '袋', '8.90', 5],
  ['P003', '原味鲜牛奶', 'CAT04', '瓶', '7.50', 6], ['P004', '厨房吸油纸', 'CAT03', '卷', '14.90', 5],
  ['P005', '乌龙茶饮料', 'CAT01', '瓶', '5.50', 10], ['P006', '每日坚果', 'CAT02', '袋', '12.80', 6],
  ['P007', '纯棉抽纸', 'CAT03', '包', '9.90', 8], ['P008', '原味酸奶', 'CAT04', '杯', '6.00', 6],
  ['P009', '便携湿巾', 'CAT03', '包', '4.50', 1], ['P010', '旅行装纸巾', 'CAT03', '包', '3.00', 2],
].map(([product_code, product_name, category_code, unit, selling_price, safety_stock]) => ({
  product_code, product_name, category_code, supplier_code: 'SUP01', unit, selling_price, safety_stock,
  stock_quantity: 0, status: '在售', purchase_price: '0.00',
}))

const records = { products, categories, suppliers, customers, employees }
const purchases = []
const sales = []
const transactions = []
const salesEvents = []
const operations = []
const outcomes = new Map()
let activeEmployee = null
let counter = 4

const byCode = (rows, field, id) => rows.find(row => row[field] === id)
const productFor = code => byCode(products, 'product_code', code)
const employeeFor = code => byCode(employees, 'employee_code', code)
const purchaseFor = id => byCode(purchases, 'purchase_no', id)
const saleFor = id => byCode(sales, 'sales_no', id)
const newest = (rows, field) => [...rows].sort((a, b) => b[field].localeCompare(a[field]))
const matches = (value, search) => String(value ?? '').toLowerCase().includes(String(search ?? '').trim().toLowerCase())
const inDates = (value, q) => (!q.start_date || value.slice(0, 10) >= q.start_date) && (!q.end_date || value.slice(0, 10) <= q.end_date)
const nextNo = prefix => `${prefix}-${today().replaceAll('-', '')}-${String(counter++).padStart(4, '0')}`
const sum = (rows, field) => decimal(rows.reduce((total, row) => total + BigInt(cents(row[field])), 0n))
const demoToday = () => today() < '2026-11-28' ? '2026-11-28' : today()
const demoNow = () => demoToday() === today() ? storeNow() : `${demoToday()}T16:00:00`

function fail(message, status = 422, code = 'INVALID_INPUT') {
  throw Object.assign(new Error(message), { status, code })
}

function session() {
  const employee = employeeFor(activeEmployee)
  const account = byCode(accounts, 'employee_code', activeEmployee)
  return employee?.is_active && account?.is_enabled ? {
    employee_code: employee.employee_code, employee_name: employee.employee_name, role: account.role,
  } : null
}

const usernameFor = value => typeof value === 'string' ? value.trim().toLowerCase() : ''
const hex = bytes => Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join('')

async function hashPassword(password, salt) {
  const encode = new TextEncoder()
  const key = await crypto.subtle.importKey('raw', encode.encode(password), 'PBKDF2', false, ['deriveBits'])
  const bits = await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt: encode.encode(salt), iterations: 600000 }, key, 256)
  return `${passwordScheme}$${salt}$${hex(new Uint8Array(bits))}`
}

function loginFailed() {
  fail('登录名或密码错误，或账号不可用。', 401, 'LOGIN_FAILED')
}

async function login(body) {
  const username = usernameFor(body.username)
  const account = byCode(accounts, 'username', username)
  if (!account || typeof body.password !== 'string' || !body.password) loginFailed()
  const expected = account.password_hash
  const salt = expected.split('$')[1]
  const actual = await hashPassword(body.password, salt)
  if (actual !== expected || account.password_hash !== expected || account.username !== username || !account.is_enabled || !employeeFor(account.employee_code)?.is_active) loginFailed()
  activeEmployee = account.employee_code
  return { user: session() }
}

function requireRole(user, ...roles) {
  if (!user) fail('请先登录。', 401, 'SESSION_REQUIRED')
  if (!roles.includes(user.role)) fail('当前岗位没有此操作权限。', 403, 'FORBIDDEN')
}

function ledger(product, time, type, source_no, quantity_change, related_no = null) {
  product.stock_quantity += quantity_change
  transactions.push({ transaction_id: transactions.length + 1, product_code: product.product_code,
    product_name: product.product_name, transaction_time: time, transaction_type: type,
    source_no, related_no, quantity_change })
}

function newPurchase(body, employee, time, id = nextNo('PO')) {
  if (!byCode(suppliers, 'supplier_code', body.supplier_code)) fail('请选择有效的供应商。')
  const items = checkedItems(body.items, 'unit_cost', true)
  const order = { purchase_no: id, supplier_code: body.supplier_code, employee_code: employee,
    purchase_date: time, received_at: null, status: '待入库', remark: body.remark || '', items }
  purchases.unshift(order)
  return order
}

function checkedItems(items, priceField, allowStopped = false) {
  if (!items?.length || new Set(items.map(row => row.product_code)).size !== items.length) fail('请至少添加一项商品，每种商品只填写一行。')
  return items.map(item => {
    const product = productFor(item.product_code)
    if (!product || (!allowStopped && product.status !== '在售')) fail(`${product?.product_name || item.product_code} 当前不可销售。`)
    if (!quantity(item.quantity)) fail(`${product.product_name} 的数量必须为正整数。`)
    if (!validPrice(item[priceField])) fail(`${product.product_name} 的单价格式不正确。`)
    return { product_code: product.product_code, product_name: product.product_name,
      quantity: item.quantity, [priceField]: decimal(cents(item[priceField])) }
  })
}

function receive(order, time) {
  if (order.status === '已入库') return order
  if (order.status !== '待入库') fail('仅待入库采购单可以确认入库。', 409, 'STATE_CONFLICT')
  for (const row of order.items) {
    if (productFor(row.product_code).stock_quantity + row.quantity > 2147483647) fail(`${row.product_name} 入库后将超出库存上限。`)
  }
  order.status = '已入库'
  order.received_at = time
  for (const row of order.items) {
    row.remaining_quantity = row.quantity
    const product = productFor(row.product_code)
    product.purchase_price = row.unit_cost
    ledger(product, time, '采购入库', order.purchase_no, row.quantity)
  }
  return order
}

function cancelPurchase(order, time, user) {
  if (order.status === '已取消') return order
  if (order.status === '已入库') {
    requireRole(user, 'manager')
    const allocated = order.items.find(item => item.remaining_quantity !== item.quantity)
    if (allocated) fail(`${allocated.product_name} 仍有销售占用，退回相关商品后才可冲销。`, 409, 'BATCH_IN_USE')
    order.status = '已取消'
    for (const item of order.items) {
      const product = productFor(item.product_code)
      const receipt = transactions.findLast(row => row.product_code === item.product_code &&
        row.transaction_type === '采购入库' && purchaseFor(row.source_no)?.status === '已入库')
      const previous = receipt && byCode(purchaseFor(receipt.source_no).items, 'product_code', item.product_code)
      product.purchase_price = previous?.unit_cost ?? '0.00'
      ledger(product, time, '采购冲销', order.purchase_no, -item.quantity)
      item.remaining_quantity = 0
    }
    return order
  }
  order.status = '已取消'
  return order
}

function batchesFor(code, time = '9999-12-31T23:59:59') {
  return purchases.filter(order => order.status === '已入库' && order.received_at <= time)
    .sort((a, b) => a.received_at.localeCompare(b.received_at) || a.purchase_no.localeCompare(b.purchase_no))
    .flatMap(order => order.items.filter(row => row.product_code === code).map(row => ({ order, row })))
}

function newSale(body, employee, time, id) {
  const customer = byCode(customers, 'customer_code', body.customer_code)
  if (body.customer_code && !customer) fail('客户档案不存在。')
  const payment_method = body.payment_method ?? 'offline'
  if (!['offline', 'balance'].includes(payment_method)) fail('请选择支付方式。')
  const balancePayment = payment_method === 'balance'
  const level = balancePayment && byCode(levels, 'member_level', customer?.member_level)
  if (balancePayment && (!level || body.member_level !== level.member_level || body.discount_bps !== level.discount_bps)) fail('会员等级或折扣已变动，请重新查询。', 409)
  const items = checkedItems(body.items, 'unit_price')
  const allocations = items.map(item => {
    const product = productFor(item.product_code)
    if (item.unit_price !== product.selling_price) fail(`${item.product_name} 的标准售价已变动，请更新后重试。`, 409, 'PRICE_CHANGED')
    item.list_unit_price = item.unit_price
    if (level) item.unit_price = discountedPrice(item.unit_price, level.discount_bps)
    if (product.stock_quantity < item.quantity) fail(`${item.product_name} 库存不足，现存 ${product.stock_quantity} ${product.unit}。`, 409, 'INSUFFICIENT_STOCK')
    let left = item.quantity
    const parts = []
    for (const { order, row } of batchesFor(item.product_code, time)) {
      const amount = Math.min(left, row.remaining_quantity)
      if (amount > 0) parts.push({ purchase_no: order.purchase_no, quantity: amount, unit_cost: row.unit_cost, returned_quantity: 0 })
      left -= amount
      if (left === 0) break
    }
    if (left) fail(`${item.product_name} 的可用批次库存需要核对。`, 409, 'BATCH_MISMATCH')
    return parts
  })
  const total = lineTotal(items, 'unit_price')
  if (body.expected_total != null && total !== body.expected_total) fail('实付金额已变动，请重新确认。', 409)
  if (balancePayment && cents(customer.balance) < cents(total)) fail('卡内余额不足。', 409)
  const order = { sales_no: id || nextNo('SO'), customer_code: body.customer_code || null, employee_code: employee,
    sales_date: time, status: '已完成', items, refunds: [], total, payment_method,
    member_level_snapshot: level ? level.member_level : null, discount_bps: level ? level.discount_bps : null }
  if (balancePayment) customer.balance = decimal(cents(customer.balance) - cents(total))
  items.forEach((item, index) => {
    item.refunded_quantity = 0
    item.allocations = allocations[index]
    item.sale_amount = lineTotal([item], 'unit_price')
    item.sale_cost = lineTotal(item.allocations, 'unit_cost')
    for (const part of item.allocations) {
      const batch = purchaseFor(part.purchase_no).items.find(row => row.product_code === item.product_code)
      batch.remaining_quantity -= part.quantity
    }
    ledger(productFor(item.product_code), time, '销售出库', order.sales_no, -item.quantity)
    salesEvents.push({ event_time: time, sales_no: order.sales_no, product_code: item.product_code,
      event_type: '销售', quantity_change: item.quantity, sales_amount: item.sale_amount,
      gross_profit: decimal(BigInt(cents(item.sale_amount)) - BigInt(cents(item.sale_cost))) })
  })
  sales.unshift(order)
  return order
}

function refund(order, body, employee, time) {
  if (!body.items?.length || new Set(body.items.map(row => row.product_code)).size !== body.items.length) fail('请至少填写一项不重复的退货商品。')
  const items = body.items.map(row => {
    const original = order.items.find(item => item.product_code === row.product_code)
    if (!original || !quantity(row.quantity) || row.quantity > remaining(original)) fail(`${original?.product_name || row.product_code} 的退货数量超过可退数量或格式不正确。`)
    if (productFor(row.product_code).stock_quantity + row.quantity > 2147483647) fail(`${original.product_name} 退货后将超出库存上限。`)
    return { product_code: row.product_code, product_name: original.product_name, quantity: row.quantity, unit_price: original.unit_price }
  })
  const entry = { request_no: body.operation_id, sales_no: order.sales_no, employee_code: employee,
    employee_name: employeeFor(employee).employee_name, occurred_at: time, items, refund_amount: lineTotal(items, 'unit_price') }
  if (order.payment_method === 'balance') {
    const customer = byCode(customers, 'customer_code', order.customer_code)
    const balance = cents(customer.balance) + cents(entry.refund_amount)
    if (balance >= 10n ** 24n) fail('退货后余额超出系统可记账范围。')
    customer.balance = decimal(balance)
  }
  for (const item of items) {
    const original = order.items.find(row => row.product_code === item.product_code)
    original.refunded_quantity += item.quantity
    let left = item.quantity
    let cost = 0n
    for (const part of original.allocations) {
      const amount = Math.min(left, part.quantity - part.returned_quantity)
      part.returned_quantity += amount
      const batch = purchaseFor(part.purchase_no).items.find(row => row.product_code === item.product_code)
      batch.remaining_quantity += amount
      cost += BigInt(amount) * BigInt(cents(part.unit_cost))
      left -= amount
      if (left === 0) break
    }
    const amount = BigInt(cents(lineTotal([item], 'unit_price')))
    ledger(productFor(item.product_code), time, '销售退货', entry.request_no, item.quantity, order.sales_no)
    salesEvents.push({ event_time: time, sales_no: order.sales_no, product_code: item.product_code,
      event_type: '退货', quantity_change: -item.quantity, sales_amount: decimal(-amount), gross_profit: decimal(cost - amount) })
  }
  order.refunds.push(entry)
  order.status = order.items.every(item => remaining(item) === 0) ? '已取消' : '部分退款'
  return entry
}

function page(rows, q) {
  const size = Math.min(Math.max(Number(q.size) || 12, 1), 100)
  const number = Math.max(Number(q.page) || 1, 1)
  return { items: rows.slice((number - 1) * size, number * size), total: rows.length }
}

function purchaseView(order) {
  return { ...order, supplier_name: byCode(suppliers, 'supplier_code', order.supplier_code)?.supplier_name,
    employee_name: employeeFor(order.employee_code)?.employee_name, total: lineTotal(order.items, 'unit_cost'),
    transactions: transactions.filter(row => row.source_no === order.purchase_no),
    operations: operations.filter(row => row.source_no === order.purchase_no).map(({ operation_id, employee_name, action, occurred_at, status, message }) => ({ operation_id, employee_name, action, occurred_at, status, message })) }
}

function saleView(order, role) {
  return { ...order, customer_name: byCode(customers, 'customer_code', order.customer_code)?.customer_name || '散客',
    employee_name: employeeFor(order.employee_code)?.employee_name,
    items: order.items.map(({ allocations, sale_cost, ...item }) => role === 'manager' ? { ...item, allocations, sale_cost } : item) }
}

function stockView(product, manager = false) {
  const stock = product.stock_quantity
  const data = { product_code: product.product_code, product_name: product.product_name, unit: product.unit,
    category_name: byCode(categories, 'category_code', product.category_code)?.category_name, safety_stock: product.safety_stock,
    status: product.status, stock_quantity: stock,
    stock_status: product.status !== '在售' ? '停售' : stock === 0 ? '缺货' : stock <= product.safety_stock ? '库存偏低' : '正常' }
  if (!manager) return data
  const batch_quantity = batchesFor(product.product_code).reduce((acc, { row }) => acc + row.remaining_quantity, 0)
  const ledger_quantity = transactions.filter(row => row.product_code === product.product_code).reduce((acc, row) => acc + row.quantity_change, 0)
  return { ...data, batch_quantity, ledger_quantity, batch_difference: stock - batch_quantity, ledger_difference: stock - ledger_quantity }
}

function report(query) {
  if (query.start_date && query.end_date && query.start_date > query.end_date) fail('开始日期不能晚于结束日期。')
  const period = query.basis !== 'order'
  const rows = period ? salesEvents.filter(row => inDates(row.event_time, query)) : sales.filter(order => inDates(order.sales_date, query)).flatMap(order => order.items.filter(item => remaining(item) > 0).map(item => {
    const count = remaining(item)
    const cost = item.allocations.reduce((total, part) => total + BigInt(part.quantity - part.returned_quantity) * BigInt(cents(part.unit_cost)), 0n)
    const amount = BigInt(count) * BigInt(cents(item.unit_price))
    return { event_time: order.sales_date, sales_no: order.sales_no, product_code: item.product_code,
      event_type: '原单净额', quantity_change: count, sales_amount: decimal(amount), gross_profit: decimal(amount - cost) }
  }))
  rows.sort((a, b) => b.event_time.localeCompare(a.event_time))
  return { ...page(rows.map(row => ({ ...row, product_name: productFor(row.product_code)?.product_name })), query),
    order_count: new Set(rows.filter(row => row.event_type !== '退货').map(row => row.sales_no)).size,
    total_sales: sum(rows, 'sales_amount'), gross_profit: sum(rows, 'gross_profit'), anomaly_count: 0 }
}

function trend(range = '7d') {
  const config = { '7d': [0, 'day'], '1m': [1, 'day'], '3m': [3, 'week'], '6m': [6, 'month'], '1y': [12, 'month'] }[range]
  if (!Array.isArray(config)) fail('请选择有效的趋势区间。')
  const [months, granularity] = config
  const end = new Date(`${demoToday()}T00:00:00Z`)
  const year = end.getUTCFullYear(), month = end.getUTCMonth(), day = end.getUTCDate()
  const lastDay = (year, month) => new Date(Date.UTC(year, month + 1, 0)).getUTCDate()
  const start = new Date(Date.UTC(year, month - months, months ? Math.min(day, lastDay(year, month - months)) + 1 : day - 6))
  const dateText = date => date.toISOString().slice(0, 10)
  const dayMs = 86400000
  const rows = salesEvents.filter(row => inDates(row.event_time, { start_date: dateText(start), end_date: dateText(end) }))
  const totals = events => ({ total_sales: sum(events, 'sales_amount'), gross_profit: sum(events, 'gross_profit'), event_count: events.length, anomaly_count: 0 })
  const buckets = []
  for (let first = start; first <= end;) {
    const span = granularity === 'month' ? lastDay(first.getUTCFullYear(), first.getUTCMonth()) - first.getUTCDate()
      : granularity === 'week' ? (7 - first.getUTCDay()) % 7 : 0
    const last = new Date(Math.min(+end, +first + span * dayMs))
    const dates = { start_date: dateText(first), end_date: dateText(last) }
    buckets.push({ ...dates, ...totals(rows.filter(row => inDates(row.event_time, dates))) })
    first = new Date(+last + dayMs)
  }
  return { range, granularity, start_date: dateText(start), end_date: dateText(end), ...totals(rows), buckets }
}

function track(body, user, action, reference, work) {
  if (typeof body.operation_id !== 'string' || !body.operation_id || body.operation_id.length > 64) fail('请提供操作编号。')
  const signature = JSON.stringify([user.employee_code, action, reference, body])
  const previous = outcomes.get(body.operation_id)
  if (previous) {
    if (previous.signature !== signature) fail('此操作编号已用于其他内容。', 409, 'OPERATION_CONFLICT')
    if (previous.status === '失败') fail(previous.message, previous.error_status, previous.error_code)
    return previous.result
  }
  const entry = { operation_id: body.operation_id, action, source_no: reference, employee_code: user.employee_code,
    employee_name: user.employee_name, occurred_at: demoNow(), signature }
  outcomes.set(body.operation_id, entry)
  operations.unshift(entry)
  try {
    entry.result = structuredClone(work(entry.occurred_at))
    entry.source_no = reference || entry.result.purchase_no || entry.result.sales_no
    entry.status = '成功'
  } catch (error) {
    Object.assign(entry, { status: '失败', message: error.message, error_status: error.status, error_code: error.code })
    throw error
  }
  return entry.result
}

const auditView = ({ signature, error_status, error_code, result, ...row }) => row

function operationView(entry, user) {
  const row = auditView(entry)
  if (['manager', 'cashier'].includes(user.role) && entry.result?.sales_no) {
    return { ...row, sales_no: entry.result.sales_no, total: entry.result.total, refund_amount: entry.result.refund_amount }
  }
  return row
}

function updateRecord(resource, id, body, user, method) {
  if (resource === 'customers' && method === 'POST') requireRole(user, 'manager', 'cashier')
  else requireRole(user, 'manager')
  const kind = catalog[resource]
  const key = kind.fields[0][0]
  const code = String(id || body[key] || '').trim()
  const row = byCode(records[resource], key, code)
  const duplicateEmployee = resource === 'employees' && method === 'POST' && employees.some(employee => employee.employee_code.localeCompare(code, 'en', { sensitivity: 'base' }) === 0)
  if (!code || (method === 'POST' && (row || duplicateEmployee))) fail(resource === 'employees' ? '工号不能为空，也不能与已有工号重复。' : '档案编码不能为空且必须唯一。', 409, 'CODE_CONFLICT')
  if (method === 'PATCH' && !row) fail('档案不存在。', 404, 'NOT_FOUND')
  const name = kind.fields[1][0]
  if ((method === 'POST' || Object.hasOwn(body, name)) && !String(body[name] ?? '').trim()) fail('请填写名称。')
  const fields = Object.fromEntries(kind.fields.filter(([field, , type]) => type !== 'readonly' && field !== key && Object.hasOwn(body, field)).map(([field]) => [field, body[field]]))
  if (resource === 'employees') {
    const changesTitle = Object.hasOwn(fields, 'job_title')
    if ((method === 'POST' || changesTitle) && !staffJobTitles.includes(fields.job_title)) fail('岗位名称请选择采购员或收银员。')
    if (row?.employee_code === activeEmployee) {
      if (changesTitle) fail('店长的岗位名称固定为店长。', 409, 'manager_protected')
      if (fields.is_active === false) fail('店长的员工档案必须保持在职。', 409, 'manager_protected')
    }
  }
  if (resource === 'products') {
    if (!byCode(categories, 'category_code', fields.category_code)) fail('请选择商品分类。')
    if (!validPrice(fields.selling_price) || !Number.isInteger(fields.safety_stock) || fields.safety_stock < 0 || !fields.unit?.trim()) fail('请检查商品单位、标准售价和安全库存。')
    fields.selling_price = decimal(cents(fields.selling_price))
  }
  if (resource === 'customers') {
    if (fields.member_level != null && !byCode(levels, 'member_level', fields.member_level)) fail('请选择有效的会员等级。')
    if (Object.hasOwn(fields, 'phone')) {
      fields.phone = String(fields.phone ?? '').trim() || null
      if (fields.phone && !/^1[3-9]\d{9}$/.test(fields.phone)) fail('请输入 11 位有效手机号。')
      if (fields.phone && customers.some(customer => customer !== row && customer.phone === fields.phone)) fail('该手机号已登记。', 409)
    }
  }
  const saved = row || { [key]: code, ...(resource === 'products' ? { stock_quantity: 0, purchase_price: '0.00' } : {}),
    ...(resource === 'customers' ? { balance: '0.00', member_level: '普通' } : {}) }
  Object.assign(saved, fields)
  if (!row) records[resource].push(saved)
  return viewRecord(resource, saved, user)
}

function viewRecord(resource, row, user) {
  const data = { ...row }
  if (resource === 'products') {
    data.category_name = byCode(categories, 'category_code', row.category_code)?.category_name
    data.supplier_name = byCode(suppliers, 'supplier_code', row.supplier_code)?.supplier_name
    if (user.role === 'cashier') delete data.purchase_price
  }
  if (resource === 'customers' && user.role !== 'manager') delete data.phone
  return data
}

function accountView(employee, account) {
  return account ? { ...employee, username: account.username, role: account.role, is_enabled: account.is_enabled } : { ...employee }
}

async function updateAccount(code, body) {
  const employee = employeeFor(code)
  if (!employee) fail('员工不存在。', 404, 'NOT_FOUND')
  const username = usernameFor(body.username)
  if (body.role === 'manager' || byCode(accounts, 'employee_code', code)?.role === 'manager') fail('店长账号受保护，只能分配采购员或收银员。', 409, 'manager_protected')
  if (!/^[a-z0-9._-]{1,64}$/.test(username) || !staffRoles.includes(body.role)) fail('请输入有效的登录名并选择岗位。')
  if (body.password != null && (typeof body.password !== 'string' || (body.password !== '' && body.password.length < 8))) fail('请设置至少 8 位的密码。')
  const operator = activeEmployee
  const passwordHash = body.password ? await hashPassword(body.password, hex(crypto.getRandomValues(new Uint8Array(12)))) : null
  if (activeEmployee !== operator) fail('请先登录。', 401, 'SESSION_REQUIRED')
  requireRole(session(), 'manager')
  let account = byCode(accounts, 'employee_code', code)
  if (accounts.some(row => row.username === username && row.employee_code !== code)) fail('登录名已被使用。', 409, 'USERNAME_CONFLICT')
  if (!account && !passwordHash) fail('请设置至少 8 位的密码。')
  if (!account) {
    account = { employee_code: code }
    accounts.push(account)
  }
  const isEnabled = !!body.is_enabled
  Object.assign(account, { username, role: body.role, is_enabled: isEnabled, ...(passwordHash ? { password_hash: passwordHash } : {}) })
  return accountView(employee, account)
}

function dispatch(path, method, body, q) {
  const [, resource, rawId, action] = path.split('/')
  const id = rawId && decodeURIComponent(rawId)
  const user = session()
  if (path === '/auth/session' && method === 'GET') return { user }
  if (path === '/auth/login' && method === 'POST') return login(body)
  if (path === '/auth/logout' && method === 'POST') {
    activeEmployee = null
    return { user: null }
  }
  requireRole(user, 'manager', 'buyer', 'cashier')
  if (resource === 'member-levels') {
    requireRole(user, 'manager', 'cashier')
    if (!id && method === 'GET') return levels
    requireRole(user, 'manager')
    const level = byCode(levels, 'member_level', id)
    if (!level) fail('未找到会员等级。', 404)
    if (method !== 'PATCH' || !Number.isInteger(body.discount_bps) || body.discount_bps < 1 || body.discount_bps > 10000) fail('请输入有效折扣。')
    level.discount_bps = body.discount_bps
    return level
  }
  if (path === '/customers/lookup' && method === 'POST') {
    requireRole(user, 'manager', 'cashier')
    const phone = String(body.phone ?? '').trim()
    if (!/^1[3-9]\d{9}$/.test(phone)) fail('请输入 11 位有效手机号。')
    const customer = byCode(customers, 'phone', phone)
    if (!customer) fail('未找到该手机号。请核对号码或在客户档案中登记。', 404)
    const { customer_code, customer_name, member_level, balance } = customer
    return { customer_code, customer_name, member_level, balance, discount_bps: byCode(levels, 'member_level', member_level).discount_bps }
  }
  if (resource === 'customers' && action === 'recharges' && method === 'POST') {
    requireRole(user, 'manager', 'cashier')
    return track(body, user, '会员充值', id, time => {
      const customer = byCode(customers, 'customer_code', id)
      if (!customer) fail('未找到客户档案。', 404)
      if (!/^\d{1,22}(\.\d{1,2})?$/.test(String(body.amount)) || cents(body.amount) <= 0n) fail('请输入有效充值金额。')
      const balance = cents(customer.balance) + cents(body.amount)
      if (balance >= 10n ** 24n) fail('充值后余额超出系统可记账范围。')
      customer.balance = decimal(balance)
      return { operation_id: body.operation_id, customer_code: id, amount: decimal(cents(body.amount)), balance_after: customer.balance, occurred_at: time }
    })
  }
  if (Object.hasOwn(records, resource)) {
    if (resource === 'employees') requireRole(user, 'manager')
    if (resource === 'suppliers') requireRole(user, 'manager', 'buyer')
    if (resource === 'customers') requireRole(user, 'manager', 'cashier')
    if (method !== 'GET') return updateRecord(resource, id, body, user, method)
    const rows = records[resource].filter(row => catalog[resource].fields.slice(0, 2).some(([field]) => matches(row[field], q.search)) && (!q.status || row.status === q.status))
    return page(rows.map(row => viewRecord(resource, row, user)), q)
  }
  if (resource === 'accounts') {
    requireRole(user, 'manager')
    if (method === 'PUT') return updateAccount(id, body)
    return page(employees.map(employee => accountView(employee, byCode(accounts, 'employee_code', employee.employee_code)))
      .filter(row => [row.employee_code, row.employee_name, row.username].some(value => matches(value, q.search))), q)
  }
  if (resource === 'purchases') {
    requireRole(user, 'manager', 'buyer')
    if (!id && method === 'POST') return track(body, user, '创建采购', null, time => purchaseView(newPurchase(body, user.employee_code, time)))
    if (!id) return page(newest(purchases, 'purchase_date').map(purchaseView).filter(order =>
      [order.purchase_no, order.supplier_name].some(value => matches(value, q.search)) && (!q.status || order.status === q.status) && inDates(order.purchase_date, q)), q)
    const order = purchaseFor(id)
    if (!order) fail('采购单不存在。', 404, 'NOT_FOUND')
    if (action === 'receive') return track(body, user, '确认入库', id, time => purchaseView(receive(order, time)))
    if (action === 'cancel') return track(body, user, '取消或冲销采购', id, time => purchaseView(cancelPurchase(order, time, user)))
    if (method === 'PATCH') {
      if (order.status !== '待入库') fail('仅待入库采购单可以编辑。', 409, 'STATE_CONFLICT')
      if (!byCode(suppliers, 'supplier_code', body.supplier_code)) fail('请选择有效的供应商。')
      const items = checkedItems(body.items, 'unit_cost', true)
      Object.assign(order, { items, supplier_code: body.supplier_code, remark: body.remark || '' })
    }
    return purchaseView(order)
  }
  if (resource === 'sales') {
    requireRole(user, 'manager', 'cashier')
    if (!id && method === 'POST') return track(body, user, '销售开单', null, time => saleView(newSale(body, user.employee_code, time), user.role))
    if (!id) return page(newest(sales, 'sales_date').filter(order => matches(order.sales_no, q.search) && (!q.status || order.status === q.status) && inDates(order.sales_date, q)).map(order => saleView(order, user.role)), q)
    const order = saleFor(id)
    if (!order) fail('销售单不存在。', 404, 'NOT_FOUND')
    if (action === 'refunds') return track(body, user, '原单退货', id, time => refund(order, body, user.employee_code, time))
    return saleView(order, user.role)
  }
  if (resource === 'operations') {
    if (id) {
      const entry = outcomes.get(id)
      if (!entry || (user.role !== 'manager' && entry.employee_code !== user.employee_code)) fail('暂未查到该操作。', 404, 'NOT_FOUND')
      return operationView(entry, user)
    }
    requireRole(user, 'manager')
    return page(operations.filter(row => [row.source_no, row.employee_name, row.action, row.operation_id].some(value => matches(value, q.search)) && (!q.status || row.status === q.status) && inDates(row.occurred_at, q)).map(auditView), q)
  }
  if (resource === 'inventory') {
    requireRole(user, 'manager', 'buyer')
    if (id === 'ledger') return page(transactions.filter(row => (!q.product_code || row.product_code === q.product_code) && (!q.status || row.transaction_type === q.status)
      && [row.source_no, row.related_no, row.product_code, row.product_name].some(value => matches(value, q.search)) && inDates(row.transaction_time, q)).sort((a, b) => b.transaction_time.localeCompare(a.transaction_time) || b.transaction_id - a.transaction_id), q)
    if (id === 'batches') return page(batchesFor(q.product_code).map(({ order, row }) => ({ purchase_no: order.purchase_no, received_at: order.received_at, ...row })), q)
    if (id === 'reconciliation') requireRole(user, 'manager')
    const rows = products.map(row => stockView(row, id === 'reconciliation')).filter(row =>
      [row.product_code, row.product_name].some(value => matches(value, q.search)) && (!q.status || row.stock_status === q.status))
    if (id === 'alerts') return page(rows.filter(row => ['缺货', '库存偏低'].includes(row.stock_status)), q)
    if (id === 'reconciliation') {
      const sales_differences = sales.flatMap(order => order.items.map(item => {
        const allocated = item.allocations.reduce((acc, part) => acc + part.quantity, 0)
        const returned = item.allocations.reduce((acc, part) => acc + part.returned_quantity, 0)
        return { sales_no: order.sales_no, product_code: item.product_code, product_name: item.product_name,
          net_quantity: remaining(item), allocated_quantity: allocated - returned,
          sold_difference: item.quantity - allocated, returned_difference: item.refunded_quantity - returned }
      })).filter(row => (row.sold_difference || row.returned_difference) && [row.sales_no, row.product_code, row.product_name].some(value => matches(value, q.search)))
      return { ...page(q.differences === '1' ? rows.filter(row => row.batch_difference || row.ledger_difference) : rows, q), sales_differences }
    }
    return page(rows, q)
  }
  if (resource === 'reports') {
    requireRole(user, 'manager')
    return id === 'trend' ? trend(q.range) : report(q)
  }
  if (resource === 'overview') {
    requireRole(user, 'manager')
    const alerts = products.map(row => stockView(row)).filter(row => ['缺货', '库存偏低'].includes(row.stock_status))
    const day = salesEvents.filter(row => inDates(row.event_time, { start_date: demoToday(), end_date: demoToday() }))
    return { net_sales: sum(day, 'sales_amount'), sales_count: new Set(day.filter(row => row.event_type === '销售').map(row => row.sales_no)).size,
      purchase_count: purchases.filter(row => row.status === '待入库').length, alert_count: alerts.length, alerts: alerts.slice(0, 5),
      purchases: newest(purchases, 'purchase_date').slice(0, 4).map(purchaseView), sales: newest(sales, 'sales_date').slice(0, 5).map(order => saleView(order, user.role)) }
  }
  fail('页面查询路径不存在。', 404, 'NOT_FOUND')
}

const seedRows = values => values.map(([product_code, quantity, unit_cost]) => ({ product_code, quantity, unit_cost }))
receive(newPurchase({ supplier_code: 'SUP01', items: seedRows([['P001', 10, '1.00'], ['P002', 10, '4.20'], ['P004', 18, '8.00'], ['P005', 26, '2.50'], ['P006', 20, '7.00'], ['P007', 12, '6.00'], ['P008', 10, '3.00'], ['P009', 1, '2.00']]) }, 'EMP002', '2026-11-18T09:00:00', 'PO-20261118-0001'), '2026-11-19T09:30:00')
receive(newPurchase({ supplier_code: 'SUP02', items: seedRows([['P001', 10, '2.00']]) }, 'EMP002', '2026-11-20T09:00:00', 'PO-20261120-0002'), '2026-11-21T10:30:00')
newSale({ items: [{ product_code: 'P001', quantity: 12, unit_price: '3.00' }] }, 'EMP003', '2026-11-27T11:20:00', 'SO-20261127-0001')
newSale({ customer_code: 'CUS001', items: [{ product_code: 'P002', quantity: 5, unit_price: '8.90' }, { product_code: 'P007', quantity: 2, unit_price: '9.90' }] }, 'EMP003', `${demoToday()}T09:20:00`, 'SO-DEMO-0002')
receive(newPurchase({ supplier_code: 'SUP01', items: seedRows([['P005', 10, '2.70']]) }, 'EMP001', '2026-11-22T10:00:00', 'PO-20261122-0003'), '2026-11-23T14:00:00')
newPurchase({ supplier_code: 'SUP02', items: seedRows([['P003', 12, '4.00'], ['P008', 8, '3.10']]) }, 'EMP002', `${demoToday()}T10:00:00`, 'PO-DEMO-0004')
const crossMonth = newSale({ items: [{ product_code: 'P004', quantity: 2, unit_price: '14.90' }] }, 'EMP003', '2026-11-27T15:20:00', 'SO-20261127-0003')
refund(crossMonth, { operation_id: 'REF-DEMO-1201', items: [{ product_code: 'P004', quantity: 1 }] }, 'EMP003', '2026-12-01T09:45:00')
Object.assign(productFor('P010'), { stock_quantity: 2, status: '停售' })
operations.push(
  { operation_id: 'LOG-DEMO-RECEIVE', action: '确认入库', source_no: 'PO-20261120-0002', employee_code: 'EMP001', employee_name: employeeFor('EMP001').employee_name, occurred_at: '2026-11-21T10:30:00', status: '成功' },
  { operation_id: 'REF-DEMO-1201', action: '原单退货', source_no: crossMonth.sales_no, employee_code: 'EMP003', employee_name: employeeFor('EMP003').employee_name, occurred_at: '2026-12-01T09:45:00', status: '成功' },
)
for (const entry of operations) outcomes.set(entry.operation_id, entry)

let queue = Promise.resolve()

export function request(path, { method = 'GET', body = {}, query = {} } = {}) {
  const result = queue.then(async () => structuredClone(await dispatch(path, method, body, query)))
  queue = result.catch(() => {})
  return result.catch(error => {
    if (error.code === 'SESSION_REQUIRED' && typeof window !== 'undefined') window.dispatchEvent(new Event('session-expired'))
    throw error
  })
}
