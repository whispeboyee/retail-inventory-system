# Flask API 接入约定

已接通会话、账号、档案、库存管理、经营概览、采购、销售、退货、会员充值、操作记录和销售报表。启动步骤见 [项目 README](../README.md)，验收结果见 [检查与测试报告](CHECKS.md)。

Vue 通过同源 `/api` 请求。成功响应统一为 `{ "data": ... }`。错误响应包含 `error.code` 和面向店员的中文 `error.message`。常用状态为 `401` 会话失效、`403` 无权、`404` 未查到、`409` 状态或操作编号冲突、`422` 输入无效。业务失败使用有明确错误内容的响应，连接异常和 `5xx` 后按操作编号核对。

列表支持 `page`（从 1 开始）与 `size`（上限 100），返回 `{ "items": [], "total": 0 }`。列表默认按业务时间倒序，档案按编码稳定排序。日期参数 `start_date`、`end_date` 以 `YYYY-MM-DD` 表示并包含首尾。时间为 `Asia/Shanghai` 的 ISO 8601 日期时间。数量是整数，金额是两位小数字符串，布尔值用 JSON `true` 或 `false`。字段名称使用 `snake_case`。

## 会话与档案

| 方法和路径（均在 `/api` 下） | 请求与返回 |
| --- | --- |
| `GET /auth/session` | 返回 `{ user, csrf_token }`。匿名时 `user` 为 `null`，仍返回登录所用 CSRF 令牌。用户对象含 `employee_code`、`employee_name`、`role`。 |
| `POST /auth/login` | 接收 `{ username, password }`，返回 `{ user, csrf_token }` 并设置新的会话 Cookie 和 CSRF 令牌。 |
| `POST /auth/logout` | 清除会话，返回 `{ user: null, csrf_token }`。 |
| `GET /accounts` | 店长查询。`search` 查工号、员工名或登录名。每行含 `employee_code`、`employee_name`、`is_active`、`username`、`role`、`is_enabled`。未开户账号字段为空。 |
| `PUT /accounts/:employee_code` | 店长创建或编辑采购员、收银员账号，接收 `{ username, role, is_enabled, password? }`。新账号必须设密码，编辑时省略密码表示保留原密码。分配店长岗位或编辑店长账号返回 `409 manager_protected`。 |
| `GET /products`、`/categories`、`/suppliers`、`/customers`、`/employees` | `search` 按对应编码或名称查询；商品额外接受 `status=在售` 或 `停售`。字段见下方。 |
| `POST /:resource`、`PATCH /:resource/:code` | 创建或编辑档案，返回单条档案。创建时带编码，编辑时用路径指定原编码。商品库存和最近进价仅由业务过程维护。 |

账号以 `employee_account` 和 `employee` 联查。写入请求校验会话及 `X-CSRF-Token`，包括登录和退出。Cookie 使用 `HttpOnly` 和 `SameSite=Lax`，HTTPS 使用 `Secure`。账号停用、员工停用、修改密码或岗位时，在事务内递增 `auth_version`。每次请求核对账号、员工状态与版本，公开错误使用统一的登录失败消息。用 Werkzeug `check_password_hash` 验证存储的哈希。正式库通过 `retail_inventory_create_manager.sql` 注册唯一店长，预览库由样例提供店长。对店长员工档案提交 `is_active: false` 同样返回 `409 manager_protected`。

| 档案资源 | 字段 |
| --- | --- |
| `products` | `product_code`、`product_name`、`category_code`、`category_name`、`supplier_code`、`supplier_name`、`unit`、`selling_price`、`safety_stock`、`status`、`stock_quantity`、`purchase_price`。名称联查字段和库存字段只读。 |
| `categories` | `category_code`、`category_name`、`description` |
| `suppliers` | `supplier_code`、`supplier_name`、`contact_name`、`phone`、`address` |
| `customers` | `customer_code`、`customer_name`、`phone`、`member_level`、`balance`（只读） |
| `employees` | `employee_code`、`employee_name`、`job_title`、`phone`、`hire_date`、`is_active` |

店长可读写所有档案。采购员可读商品、分类和供应商。收银员可读商品、分类与客户，可创建客户。客户历史联系方式仅店长可读，采购成本仅店长和采购员可读。账号 API 只面向店长，响应不含密码和哈希。

新增员工的 `job_title` 必填，只接受 `采购员` 或 `收银员`。修改普通员工岗位名称时也只接受这两个选项。旧档案可省略 `job_title` 以保留原值。店长岗位名称固定。员工档案的岗位名称用于展示，账号的 `role` 用于应用授权。

## 会员

| 方法和路径 | 请求与返回 |
| --- | --- |
| `POST /customers/lookup` | 店长、收银员提交 `{ phone }`。归一化后精确匹配。返回 `customer_code`、`customer_name`、`member_level`、`discount_bps` 和 `balance`。查无档案返回 `404`。 |
| `GET /member-levels` | 店长、收银员读取三个等级及 `discount_bps`。 |
| `PATCH /member-levels/:level` | 店长提交 `{ discount_bps }`，返回保存后的等级。该值是 1 至 10000 的整数，例如 8500 对应 8.5 折。 |
| `POST /customers/:code/recharges` | 店长、收银员确认线下收款后提交 `{ operation_id, amount }`。金额以正数金额字符串提交。返回 `operation_id`、`customer_code`、`amount`、`balance_after`、`occurred_at`。原编号重试或查询返回同一入账记录。 |

充值通过会员接口写入，客户建档及更新接口只读取余额字段。收银员可在新增客户时为其选等级。已有客户档案由店长维护。

## 单据和操作记录

| 方法和路径 | 请求与返回 |
| --- | --- |
| `GET /purchases`、`GET /purchases/:purchase_no` | 列表筛选 `search`（单号或供应商）、`status`、下单日期。采购对象含 `purchase_no`、`supplier_code`、`supplier_name`、`employee_code`、`employee_name`、`purchase_date`、`received_at`、`status`、`remark`、`total`。详情附 `items`、`transactions`、`operations`，商品明细含 `product_code`、`product_name`、`quantity`、`unit_cost`、`remaining_quantity`。 |
| `POST /purchases`、`PATCH /purchases/:purchase_no` | 接收 `supplier_code`、`remark` 和 `items`（`product_code`、`quantity`、`unit_cost`），创建另带 `operation_id`。返回采购详情。仅待入库可编辑。 |
| `POST /purchases/:purchase_no/receive`、`/cancel` | 接收 `{ operation_id }`。取消还需 `expected_status`（确认时的 `待入库` 或 `已入库`）。返回采购详情。取消待入库单由店长或采购员办理，冲销已入库单仅店长。 |
| `GET /sales`、`GET /sales/:sales_no` | 列表筛选 `search`（单号）、`status`、成交日期。销售对象含 `sales_no`、`sales_date`、`customer_code`（散客为 `null`）、`customer_name`、`employee_code`、`employee_name`、`status`、`total`（原成交额）。详情附 `items`、`refunds`。正式单据含 `payment_method`、`member_level_snapshot` 和 `discount_bps`，旧单快照可为空。明细含 `product_code`、`product_name`、`quantity`、`refunded_quantity`、`unit_price`（成交单价）、`list_unit_price`（标准售价快照，旧单可为空）。店长可见 `allocations`，每批含 `purchase_no`、`quantity`、`returned_quantity`、`unit_cost`。 |
| `POST /sales` | 接收 `operation_id`、`customer_code`、`items`（`product_code`、`quantity`、当前标准售价 `unit_price`）、`payment_method`（`offline` 或 `balance`）及核对时的 `expected_total`。余额支付另传核对时的 `member_level`、`discount_bps`。服务端复算并返回已过账销售详情。兼容旧请求按线下收款处理。 |
| `POST /sales/:sales_no/refunds` | 接收 `operation_id` 和 `items`（`product_code`、`quantity`），按原成交价和原支付方式退货。以 `operation_id` 作退货请求号。退货记录含 `request_no`、`sales_no`、`employee_code`、`employee_name`、`occurred_at`、`refund_amount`、`payment_method`、`items`（编码、名称、数量、成交价）。 |
| `GET /operations`、`GET /operations/:operation_id` | 店长列表筛选 `search`（经办人、动作、操作编号或单号）、`status`（处理中、成功、失败）和业务日期。详情可由原操作人查询。操作含 `operation_id`、`source_no`、`employee_code`、`employee_name`、`action`、`status`、`occurred_at`、`message`。成功的销售或退货附 `payment_method` 和 `total` 或 `refund_amount`。成功的会员充值附原充值回执。 |

销售和退货面向店长、收银员，采购面向店长、采购员。服务端从会话取得经办人。操作编号按操作者、动作、单据和请求内容校验，同标识同内容返回原结果，同标识不同内容返回 `409`。销售整单写入及库存扣减在一个事务。收货、采购取消和退货独立调用对应过程。采购过程调用前先持久化操作标识，过程完成后核对实际单据状态更新结果。接口可返回处理中，以便根据原操作编号恢复。

销售开单与退货支持商品档案中的中文及含逗号编码，客户端按原编码提交。销售因库存、批次或售价等业务原因被拒绝时，整单回滚，并保留失败操作编号和原因。相同编号与内容重试返回原失败原因。店长在操作记录中可按编号查询。

## 库存、概览和报表

| 方法和路径 | 请求及返回 |
| --- | --- |
| `GET /inventory`、`/inventory/alerts` | 查 `search`（商品编码/名称）、`status`（库存状态），返回 `product_code`、`product_name`、`category_name`、`unit`、`status`、`stock_quantity`、`safety_stock`、`stock_status`。预警基于 `v_inventory_alert`。 |
| `GET /inventory/batches` | `product_code` 必填。按实际入库时间和采购单号升序返回已入库批次，含 `purchase_no`、`received_at`、`quantity`、`remaining_quantity`、`unit_cost`。 |
| `GET /inventory/ledger` | `search`（商品/SKU/来源或关联单号）、`product_code`（精确 SKU）、`status`（采购入库、采购冲销、销售出库、销售退货、库存调整）、可选 `start_date`、`end_date`（含首尾）。按业务时间和流水编号倒序。记录含 `transaction_id`、`transaction_time`、`transaction_type`、`product_code`、`product_name`、`quantity_change`、`source_no`、`related_no`。退货的 `source_no` 为退货编号，`related_no` 为原销售单号。 |
| `GET /inventory/reconciliation` | 店长查询。`search` 按商品编码或名称筛选库存行，`differences=1` 只显示有账差的库存行。库存行增加 `batch_quantity`、`ledger_quantity`、`batch_difference`、`ledger_difference`。同一结果附按商品或销售单号搜索的 `sales_differences`，含 `sales_no`、`product_code`、`product_name`、`net_quantity`、`allocated_quantity`、`sold_difference`（原售数量减原分配量）、`returned_difference`（已退数量减批次退回量）。销售差异独立于库存行分页。 |
| `GET /overview` | 店长查今日概览，返回 `net_sales`、`sales_count`、`purchase_count`（待入库数）、`alert_count` 及近期 `purchases`、`sales`、`alerts`。 |
| `GET /reports` | 店长查询。`basis=period`（发生期，默认）或 `order`（原单净额），起止日期必填。分页结果附整个区间的 `order_count`、`total_sales`、`gross_profit`、`anomaly_count`。明细含 `event_id`、`event_time`、`sales_no`、`product_code`、`product_name`、`event_type`、`quantity_change`、`sales_amount`、`gross_profit`。含成本异常的明细和区间汇总中，毛利均返回 `null`。 |
| `GET /reports/trend` | 店长查询。可选 `range=7d`（默认）、`1m`、`3m`、`6m`、`1y`。固定按发生期统计，响应含 `range`、`granularity`（`day`、`week`、`month`）和 `buckets`。区间及各分段均含 `start_date`、`end_date`、`total_sales`、`gross_profit`、`event_count`、`anomaly_count`。无交易分段金额为 `"0.00"`，有成本异常时对应毛利为 `null`。 |

现存量、预警、批次和流水面向店长及采购员。对账及报表由店长访问。报表按 PRD 口径分别调用 `sp_sales_period_summary` 或 `sp_sales_summary`，明细使用对应视图。数量跨批次差异和缺失批次成本进入异常提示，可跳到库存对账。日期按 `Asia/Shanghai` 计算。
