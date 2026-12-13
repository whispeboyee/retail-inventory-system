# 商店进销存管理系统（MySQL 8.0）深度技术解析手册

## 1. 系统整体架构与设计演进

本项目是基于 **MySQL 8.0**、`InnoDB` 和 `utf8mb4` 的单店进销存数据库。[演示数据版](retail_inventory.sql)和[空库版](retail_inventory_init.sql)都创建 `retail_inventory`、员工应用账号及工作台操作记录，覆盖采购收货、销售出库、FIFO 批次成本、销售退货、采购冲销和库存对账。

### 数据库核心对象

- **16 张表**，包含员工应用账号、工作台操作记录、会员等级和余额流水。
- **15 个触发器**，包括 13 个单据和库存触发器，以及 2 个工作台触发器。
- **3 个视图**，即库存预警 `v_inventory_alert`、原单净额明细 `v_sales_detail` 和销售退货发生期流水 `v_sales_period_event`。
- **6 个业务入口过程**，包括 `sp_refund_sales_order`、`sp_cancel_sales_order`、`sp_receive_purchase_order`、`sp_cancel_purchase_order`、`sp_sales_summary` 和 `sp_sales_period_summary`。两种销售退货入口共用内部过程 `sp_refund_sales_order_internal`。样例装载过程在导入时调用，随后删除。

---

## 2. 数据库表结构深度解析

### 2.1 基础主数据表（4 张）

#### 1. 商品分类表 (`category`)
用于管理平铺的商品分类，支持按品类聚合库存成本与毛利。
* **`category_code` (`VARCHAR(20)`, PK)**：分类业务编码（如 `'CAT01'`），采用业务编码作主键避免无意义自增 ID 带来的关联歧义。
* **`category_name` (`VARCHAR(60)`, NOT NULL, UNIQUE)**：分类名称（如 `'饮料'`），唯一索引防止重复建类。
* **`description` (`VARCHAR(255)`)**：分类说明。
* **`created_at` (`DATETIME`, DEFAULT CURRENT_TIMESTAMP)**：创建时间。

#### 2. 供应商档案表 (`supplier`)
记录上游供货商信息，作为采购单与商品默认供货源的关联基础。
* **`supplier_code` (`VARCHAR(20)`, PK)**：供应商编码（如 `'SUP01'`）。
* **`supplier_name` (`VARCHAR(120)`, NOT NULL, INDEX `idx_supplier_name`)**：供应商名称，建有普通索引加速名称模糊/前缀检索。
* **`contact_name` / `phone` / `address`**：业务联系人、联系电话及发货地址。
* **`created_at` (`DATETIME`)**：建档时间。

#### 3. 客户与会员表 (`customer`)
记录零售终端客户及大客户（如校园便利店、办公室）信息。
* **`customer_code` (`VARCHAR(20)`, PK)**：客户编码（如 `'CUS001'`）。
* **`customer_name` (`VARCHAR(100)`, NOT NULL, INDEX `idx_customer_name`)**：客户姓名或单位名称。
* **`phone` (`VARCHAR(30)`, 唯一索引 `uq_customer_phone`)** 为归一化手机号，可为空。
* **`member_level` (`VARCHAR(10)`, FK, 默认普通)** 关联 `member_level` 的等级主键。
* **`balance` (`DECIMAL(24,2)`, 默认零)** 为非负卡内余额，随充值、消费和原单返还在对应事务内更新。
* **`created_at` (`DATETIME`)**：注册时间。

#### 4. 员工档案表 (`employee`)
用于绑定采购单采购员与销售单收银员的责任归属。
* **`employee_code` (`VARCHAR(20)`, PK)**：员工工号（如 `'EMP001'`）。
* **`employee_name` (`VARCHAR(60)`, NOT NULL)**：员工姓名。
* **`job_title` (`VARCHAR(60)`)**：档案上的岗位名称。应用新增员工时必填，仅支持 `采购员`、`收银员`。店长档案岗位固定。旧档案保留已有的岗位名称，应用权限由 `employee_account.role` 决定。
* **`phone` / `hire_date`**：联系电话与入职日期。
* **`is_active` (`TINYINT(1)`, DEFAULT `1`)**：在职状态标识（`1` 在职，`0` 离职，采用逻辑停用而非物理删除以保护历史单据外键）。

---

### 2.2 商品核心主表（1 张）

#### 5. 商品信息表 (`product`)
存储商品的静态属性、参考价格、实时总库存及安全库存阈值。
* **`product_code` (`VARCHAR(40)`, PK)**：商品 SKU 编码（如 `'P001'`）。
* **`product_name` (`VARCHAR(120)`, NOT NULL, INDEX `idx_product_name`)**：商品名称。
* **`category_code` (`VARCHAR(20)`, FK)**：外键关联 `category(category_code)`，建有索引 `idx_product_category`。
* **`supplier_code` (`VARCHAR(20)`, FK)**：默认主供应商，外键关联 `supplier(supplier_code)`，建有索引 `idx_product_supplier`。
* **`purchase_price` (`DECIMAL(10,2)`, CHECK `>= 0`)**：最近一笔仍有效的采购入库单价，按采购入库流水编号确定入账顺序。无有效入库时存 `0.00`，界面要求手工填写采购单价。销售毛利按 FIFO 批次真实成本核算。
* **`selling_price` (`DECIMAL(10,2)`, CHECK `>= 0`)**：当前标准零售单价。
* **`stock_quantity` (`INT`, CHECK `>= 0`)**：当前实时可用总库存，由触发器与冲销存储过程自动维护，数据库层面通过 `CHECK (stock_quantity >= 0)` 兜底杜绝负库存。
* **`safety_stock` (`INT`, DEFAULT `5`, CHECK `>= 0`)**：安全库存预警下限，低于或等于此值将触发库存预警视图。
* **`unit` (`VARCHAR(20)`, DEFAULT `'件'`)**：计量单位（如 `'瓶'`、`'包'`、`'袋'`）。
* **`status` (`ENUM('在售','停售')`, DEFAULT `'在售'`)**：上下架状态。
* **`created_at` / `updated_at`**：记录创建时间及 `ON UPDATE CURRENT_TIMESTAMP` 自动更新时间戳。

---

### 2.3 采购业务与批次表（2 张）

#### 6. 采购订单主表 (`purchase_order`)
* **`purchase_no` (`VARCHAR(40)`, PK)**：采购单号（如 `'PO20261101001'`）。
* **`supplier_code` (`VARCHAR(20)`, FK)**：供货商编码，建有复合索引 `idx_purchase_supplier_date (supplier_code, purchase_date)` 加速供应商对账查询。
* **`employee_code` (`VARCHAR(20)`, FK)**：经办采购员编码。
* **`purchase_date` (`DATETIME`, INDEX `idx_purchase_date`)** 表示下单时间。
* **`received_at` (`DATETIME`, 可为 `NULL`)** 保存实际入库时间。待入库单在确认时填入，FIFO 按入库时间排序，同一时刻按采购单号排序。
* **`status` (`ENUM('待入库','已入库','已取消')`, DEFAULT `'待入库'`)**：采购单生命周期状态。
* **`remark` (`VARCHAR(255)`)**：采购备注。

#### 7. 采购订单明细表 (`purchase_order_detail`)
* **`purchase_no` & `product_code` (复合主键 PK)**：确保同一张采购单内同一商品不出现重复行。
* **`quantity` (`INT`, CHECK `> 0`)**：本次采购进货数量。
* **`remaining_quantity` (`INT`, CHECK `>= 0 AND <= quantity`)**：**【FIFO 核心字段】** 该采购批次当前剩余尚未被售出的库存数量。每次销售出库按时间顺序扣减此字段，退货时按批次加回此字段。
* **`unit_cost` (`DECIMAL(10,2)`, CHECK `>= 0`)**：该批次商品的实际采购进货单价。

---

### 2.4 销售业务与批次成本追踪表（3 张）

#### 8. 销售订单主表 (`sales_order`)
* **`sales_no` (`VARCHAR(40)`, PK)**：销售单号（如 `'SO20261102001'`）。
* **`customer_code` (`VARCHAR(20)`, FK, 可为 `NULL`)**：客户编码。允许为 `NULL` 以兼容未登记会员的“散客消费”（如 `'SO20261122001'`），建有复合索引 `idx_sales_customer_date`。
* **`employee_code` (`VARCHAR(20)`, FK)**：收银/销售员工编码。
* **`sales_date` (`DATETIME`, INDEX `idx_sales_date`)**：销售成交时间。
* **`status` (`ENUM('已完成','部分退款','已取消')`, DEFAULT `'已完成'`)**：支持全额成交、部分退货以及整单作废三种状态。
* **`remark` (`VARCHAR(255)`)**：订单备注。

#### 9. 销售订单明细表 (`sales_order_detail`)
* **`sales_no` & `product_code` (复合主键 PK)**：锁定单据与商品的唯一明细行。
* **`quantity` (`INT`, CHECK `> 0`)**：客户下单时的原始购买数量（落库后保持只读，作为原始交易凭证）。
* **`refunded_quantity` (`INT`, DEFAULT `0`, CHECK `>= 0 AND <= quantity`)**：**【部分退款核心字段】** 该商品在当前订单中累计已办理退货的数量。新增销售明细时必须为零，退货过程更新该字段。实际净销量通过 `quantity - refunded_quantity` 动态得出。
* **`unit_price` (`DECIMAL(10,2)`, CHECK `>= 0`)**：成交时的实际销售单价。
* **`unit_cost` (`DECIMAL(10,2)`, CHECK `>= 0`)**：下单时刻商品主表上的参考成本快照。

#### 10. 销售批次成本分配表 (`sales_order_detail_batch`)
一行销售明细可以消耗多个进价不同的采购批次。该表逐批保存分配量、退回量和采购成本，用于核算该行销售的毛利。
* **`sales_no`, `product_code`, `purchase_no` (三元复合主键 PK)**：精确标识“某张销售单的某个商品，消耗了哪一张采购单的库存”。
* **`allocated_quantity` (`INT`, CHECK `> 0`)**：从 `purchase_no` 对应采购批次中实际分配扣减的数量。
* **`returned_quantity` (`INT`, DEFAULT `0`, CHECK `>= 0 AND <= allocated_quantity`)**：当发生部分或全额退货时，退回到该采购批次的数量。
* **`unit_cost` (`DECIMAL(10,2)`)**：直接继承自 `purchase_order_detail.unit_cost` 的该批次**真实进货单价**。

---

### 2.5 库存流水与退货记录（2 张）

#### 11. 库存变动流水表 (`stock_transaction`)
记录每笔库存增减。更新和删除流水会被触发器拒绝，业务角色无需获得流水写入权限。按商品汇总流水可与主表库存及已入库批次余量核对。
* **`transaction_id` (`BIGINT`, PK, AUTO_INCREMENT)**：全局递增流水号。
* **`product_code` (`VARCHAR(40)`, FK)**：商品编码，建有复合索引 `idx_stock_product_time (product_code, transaction_time)` 用于快速绘制单品库存变动曲线。
* **`transaction_type` (`ENUM('采购入库','销售出库','库存调整')`)**：业务动因类型（单据冲销统一记为 `'库存调整'`）。
* **`quantity_change` (`INT`)**：变动数量（正数表示入库/退货恢复，负数表示出库/采购作废扣减）。
* **`reference_no` (`VARCHAR(40)`, INDEX `idx_stock_reference`)**：关联的源单据号（`purchase_no` 或 `sales_no`），实现账实双向穿透查询。
* **`transaction_time` (`DATETIME`)** 保存业务发生时间。采购入库取 `received_at`，销售出库取 `sales_date`，销售退货及采购冲销取办理时间。
* **`recorded_at` (`DATETIME`)** 保存流水实际写入时间。历史样例的发生时间与导入时间可不同。
* **`remark` (`VARCHAR(255)`)**：变动原因说明。
* **`refund_id` / `refund_amount` / `reversed_cost`** 记录销售退货对应的请求、按成交价计算的退款金额以及按原批次计算的冲回成本。每个退款请求对同一商品只写一条流水。

#### 12. 销售退货请求表 (`sales_refund`)

- **`refund_id`** 是系统生成的退货主键，关联相应库存流水。
- **`request_no` (`VARBINARY(64)`)** 是业务侧提供的唯一重试编号，按字节比较。沿用同一编号、原销售单、经办人及参数可安全重试。
- **`sales_no` / `employee_code` / `occurred_at`** 保存原销售单、经办人和办理时间。
- **`product_codes` / `quantities`** 保存规范化后的调用参数，供重试核对。两项为空表示退掉该单剩余的所有商品。三参数兼容过程的请求编号和经办人为 `NULL`。

---

### 2.6 员工应用账号

#### 13. 员工应用账号表 (`employee_account`)

| 字段 | 约束和用途 |
| --- | --- |
| `employee_code` | `VARCHAR(20)`，主键并外键关联 `employee`。一名员工最多一个账号。历史档案通过停用保留。 |
| `username` | `VARCHAR(64)`，ASCII、不区分大小写、唯一。Flask 在入库前去除首尾空白、转小写，并校验字母、数字、点、下划线和连字符。 |
| `password_hash` | `VARCHAR(255)`，ASCII、区分大小写、非空。保存 Flask 服务端生成的带盐密码哈希，密码和哈希字段均不进入 API 响应。 |
| `role` | `ENUM('manager','buyer','cashier')`，对应店长、采购员和收银员。`employee.job_title` 用于展示。 |
| `is_enabled` | `TINYINT(1)`，默认 `1`，只允许 `0` 或 `1`。登录和业务写入同时检查此字段与 `employee.is_active`。 |
| `auth_version` | 正整数，默认 `1`。停用员工、修改密码、岗位或账号启停时，在同一事务递增版本。会话持有旧版时重新登录。 |
| `created_at`、`updated_at` | 创建和最近修改时间。按门店时区记录。 |

Flask 保存会话和 CSRF 状态，使用按角色授权的业务接口获取单据并过账。业务接口根据服务端会话取得经办人。员工账号属于门店应用，MySQL 连接由独立数据库服务账号持有。密码哈希的查询和写入权限只授权给受控的认证与账号管理路径。正式环境的首个店长由 Flask 初始化命令绑定在职员工并交互设定密码。

### 2.7 门店工作台操作记录

#### 14. 工作台操作记录表 (`workbench_operation`)

工作台用这张表保存创建采购单、确认入库、取消采购、整单冲销、销售开单、原单退货及会员充值的办理结果。提交超时后，页面可以按原操作编号查询结果，或以同一编号及相同参数重试，避免重复入库、开单或退货。按商品记录数量变化的是 `stock_transaction`，按单次提交记录经办人和结果的是 `workbench_operation`。

| 字段 | 约束和用途 |
| --- | --- |
| `operation_id` | `VARCHAR(64)`，ASCII、区分大小写的主键。同一次提交重试沿用原编号，原单退货同时将其用作 `sales_refund.request_no`。 |
| `employee_code` | 外键关联 `employee`。Flask 根据会话记录实际经办人。 |
| `action`、`source_no` | 操作类型和采购或销售单号。组合索引 `idx_workbench_source (source_no, occurred_at)` 支持按单号和时间查找。 |
| `request_hash` | `CHAR(64)`，保存 Flask 计算的请求 SHA-256 摘要。复用编号时核对经办人、操作类型和请求参数。 |
| `status`、`occurred_at`、`message` | 办理状态为“处理中”“成功”或“失败”，记录办理时间及可选的失败原因。 |

店长可以查询操作记录列表。采购员和收银员可按编号查询本人提交的操作。历史单据仍通过各自的采购、销售和退款记录查询，初始化和升级都没有为历史单据回填工作台操作记录。

## 3. 触发器与库存流转

| 写入环节 | 数据库行为 |
| --- | --- |
| 创建采购或销售单 | 检查经办员工在职。创建已入库采购单时填充或校验 `received_at`，常规采购由待入库状态开始。 |
| 新增采购明细 | 锁定主单并拒绝向已取消单据追加。待入库批次的余量为零，已入库批次的初始余量为采购数量，并同步商品库存、参考进价和入库流水。 |
| 新增销售明细 | 依次锁定销售主单和商品库存行，校验主单为已完成、商品在售、库存充足且已退数量为零。 |
| 销售出库 | 扣减商品库存并写出库流水。按 `received_at, purchase_no` 从销售时点已入库且有余量的批次扣减，并保存每批数量与成本。找不到足够的可用批次时，抛出错误并撤销该写入。 |
| 修改或删除过账记录 | 限制修改已过账销售的单号、商品、数量和单价等字段，限制修改或删除已过账及已取消的采购明细。库存流水只允许追加。用列级授权限制业务账号直接改状态、库存和已退数量。 |

### 工作台操作与事务

创建采购单和销售开单由 Flask 在单据写入事务中登记成功。确认入库、取消采购、整单冲销和原单退货由各自的存储过程管理事务。Flask 先提交“处理中”记录，再用同一个 MySQL 连接设置 `@workbench_operation` 和 `@workbench_auth_version` 后调用过程，并在调用结束后清理变量。

| 触发器 | 校验与写入 |
| --- | --- |
| `trg_workbench_purchase_status` | 更新采购主单状态后，匹配工作台记录的编号、单号、操作和状态变化。店长可冲销已入库单，采购员可确认或取消待入库单。 |
| `trg_workbench_refund` | 插入退货请求后，核对操作编号、原销售单和经办人。岗位须为店长或收银员。 |

两个触发器都复核员工在职、账号启用及会话版本，并在存储过程的同一事务中将操作标为“成功”。校验失败会抛出业务错误，由存储过程回滚库存和单据改动，Flask 再登记可识别的失败原因。若业务已提交但 HTTP 响应丢失，原编号仍可查到成功结果。手工调用存储过程或导入演示数据时，如果未设置工作台操作变量，就沿用原有数据库逻辑。

---

## 4. 业务分析视图指标详解（3 个视图）

### 4.1 库存预警视图 (`v_inventory_alert`)
用于店长与采购员日常巡检，自动筛选出库存低于或等于安全库存的在售商品，并给出分级预警标签。
* **输出字段与业务指标说明**：
  * `product_code` / `product_name` / `category_name`：商品编码、名称及所属品类名称。
  * `stock_quantity`：当前实时库存数量。
  * `safety_stock`：设定的安全库存警戒线。
  * **`stock_status`（计算指标）**：
    * 当 `stock_quantity = 0` 时，标记为 **`'缺货'`**（最高优先级紧急补货）；
    * 当 `0 < stock_quantity <= safety_stock` 时，标记为 **`'库存偏低'`**（常规补货提醒）。

### 4.2 销售毛利明细宽表视图 (`v_sales_detail`)
全系统最核心的财务与业务分析数据源，彻底融合了**部分退款净销量口径**与 **FIFO 多批次加权真实成本**。
* **数据过滤条件（口径控制）**：
  * `WHERE so.status IN ('已完成', '部分退款') AND (sod.quantity - sod.refunded_quantity) > 0`
  * 自动剔除 `'已取消'` 的整单作废订单，保留 `'部分退款'` 订单中未退货商品的正常业绩，并过滤掉单项已全额退完的明细行。
* **输出字段与财务指标公式详解**：
  * **基础维度字段**：`sales_no`（单号）、`sales_date`（日期）、`employee_name`（收银员）、`customer_name`（客户名，`LEFT JOIN` 兼容散客 `NULL`）、`product_code`、`product_name`、`category_name`。
  * **`net_quantity`（净销售数量）**：
    $$\text{net\_quantity} = \text{sod.quantity} - \text{sod.refunded\_quantity}$$
  * **`unit_price`（实际成交单价）**：取自 `sales_order_detail.unit_price`。
  * 视图从销售明细左连接批次表。缺少批次时保留该行，`allocated_net_quantity` 为零。批次净分配量与净销量不一致时，成本和毛利为 `NULL`，净销售额仍按原成交单价计算。
  * **`allocated_net_quantity`（FIFO 批次净消耗总量）**：用于与 `net_quantity` 交叉核验账目平齐，公式为：
    $$\text{allocated\_net\_quantity} = \sum (\text{sdb.allocated\_quantity} - \text{sdb.returned\_quantity})$$
  * **`weighted_unit_cost`（FIFO 加权实际单位成本）**：当一笔销售跨越多个不同进价的采购批次时，动态计算其真实平均单位成本（使用 `NULLIF` 防止除零异常）：
    $$\text{weighted\_unit\_cost} = \frac{\sum (\text{sdb.allocated\_quantity} - \text{sdb.returned\_quantity}) \times \text{sdb.unit\_cost}}{\text{NULLIF}\left(\sum (\text{sdb.allocated\_quantity} - \text{sdb.returned\_quantity}), 0\right)}$$
  * **`sales_amount`（单行净销售额）**：
    $$\text{sales\_amount} = (\text{sod.quantity} - \text{sod.refunded\_quantity}) \times \text{sod.unit\_price}$$
  * **`gross_profit`（单行真实历史毛利）**：按每个消耗批次的真实进价逐批计算毛利后求和，完全隔离后续采购调价的干扰：
    $$\text{gross\_profit} = \sum \left[ (\text{sdb.allocated\_quantity} - \text{sdb.returned\_quantity}) \times (\text{sod.unit\_price} - \text{sdb.unit\_cost}) \right]$$

---

### 4.3 销售与退货发生期视图 (`v_sales_period_event`)

每行对应一笔销售或退货中的一项商品。销售事件使用原销售日期及原始销售数量。批次分配量与原销售数量不一致时保留成交额，毛利为 `NULL`。退货事件使用退货流水的办理时间，数量和销售额为负值，毛利影响等于冲回成本减退款金额。`event_id` 用成交单号与商品编码或退货流水主键生成，供分页排序和明细识别。

### 4.4 已有库升级销售报表

两份初始化脚本都包含新版视图，新库按第 1 节初始化即可。已有库可按以下步骤升级两个视图。

1. 连接与后端 `DB_NAME` 一致的目标库，用 `SHOW CREATE VIEW v_sales_detail` 和 `SHOW CREATE VIEW v_sales_period_event` 保存原定义，并记录视图定义者及 `SQL SECURITY`。
2. 从 `retail_inventory.sql` 或 `retail_inventory_init.sql` 复制 `CREATE OR REPLACE VIEW v_sales_detail AS` 和 `CREATE OR REPLACE VIEW v_sales_period_event AS` 两段完整语句，每段复制到结束分号。在隔离库复验后，在 MySQL Workbench 选中目标库，使用有权限的账号执行这两段语句。可重复执行，初始化脚本整文件用于空库。
3. 核对视图定义者、`SQL SECURITY`、应用账号的查询权限及报表结果。如需恢复，将备份中的 `CREATE VIEW` 改为 `CREATE OR REPLACE VIEW` 后执行。

Flask 调用原汇总过程后，检查整个查询区间内的异常明细数。若有异常，将汇总毛利显示为“待核对”。直接调用原汇总过程时，`SUM(gross_profit)` 只汇总有毛利的行，核对时应另外检查视图中的 `gross_profit IS NULL`。

## 5. 业务存储过程

退货、采购确认和采购冲销自行开启事务，并在 SQL 异常时回滚和重新抛出。应用应独立调用这些过程。销售单头及多行销售明细由应用在同一个事务中提交。发生死锁或锁等待超时后重试整笔操作，退货重试沿用同一请求编号。

### 5.1 销售退货

`sp_refund_sales_order(p_sales_no, p_product_codes, p_quantities, p_request_no, p_employee_code)` 接收原销售单号、退货明细、唯一请求编号和在职经办员工编码。明细可用原有逗号分隔编码和数量，也可在 `p_product_codes` 传 JSON 数组并将 `p_quantities` 设为 `NULL`。JSON 数组元素含字符串 `product_code` 和正整数 `quantity`，适用于中文、逗号等商品编码。

- 明细的两个参数均为空时可退掉所有剩余商品。使用逗号分隔格式时，编码与数量列表要同时提供。商品须属于该销售单，且在一次退货中只列一次。每项退货数量须为正整数且不超过未退余量。
- 单商品订单可部分退货，也可同时对订单中全部商品办理部分退货。只要仍有净销量，主单变为“部分退款”，全部退完后变为“已取消”。
- 过程锁定原销售单，先检查是否已处理同一请求。相同编号和参数重复提交只生效一次，同一编号用于不同请求会报错。
- 退货按原批次的入库时间、采购单号顺序，逐批恢复采购余量和商品库存。批次不足时整体回滚。退货请求、销售明细、批次余量和退款流水在同一事务内写入。

`sp_cancel_sales_order(p_sales_no, p_product_codes, p_quantities)` 保留原三参数调用，可办理同样的数量冲销。新业务使用带编号和经办人的入口，以便安全重试和追踪。

已有库升级时，用 `SHOW CREATE PROCEDURE sp_refund_sales_order_internal` 备份当前定义及其 SQL 模式和定义者。在 MySQL 客户端选中目标库，使用 `DELIMITER $$`，先执行 `DROP PROCEDURE sp_refund_sales_order_internal$$`，再执行初始化脚本里对应的 `CREATE PROCEDURE sp_refund_sales_order_internal` 整段，直到过程结尾的 `END$$`，最后执行 `DELIMITER ;`。若此前直接授予了该内部过程的权限，按备份重新授权。验证历史请求号、部分退货及库存后再恢复服务。

```sql
-- SO20261102001 原来各售出 2 件。以下操作退回 P006 的 1 件和 P013 的 2 件。
CALL sp_refund_sales_order('SO20261102001', 'P006,P013', '1,2', 'REF-001', 'EMP002');
-- 再退回该销售单仍可退的全部商品。
CALL sp_refund_sales_order('SO20261102001', NULL, NULL, 'REF-002', 'EMP002');
```

### 5.2 采购确认入库 (`sp_receive_purchase_order`)

过程锁定目标采购单，要求状态为“待入库”且至少有一行明细。它以办理时的数据库时间填充 `received_at`，该时间应等于或晚于下单时间。随后初始化批次余量，增加商品库存，更新参考进价并写入入库流水，最后把主单置为“已入库”。重复确认会报错。

```sql
INSERT INTO purchase_order(purchase_no,supplier_code,employee_code)
VALUES ('PO-DEMO','SUP01','EMP001');
INSERT INTO purchase_order_detail(purchase_no,product_code,quantity,unit_cost)
VALUES ('PO-DEMO','P001',10,1.20);
CALL sp_receive_purchase_order('PO-DEMO');
```

### 5.3 采购作废冲销 (`sp_cancel_purchase_order`)

待入库采购单可直接取消。已入库采购单要求每行批次余量等于原采购数量，存在尚未退回的销售时拒绝取消。允许冲销时，过程在同一事务内扣减商品库存、回算参考进价、写入负数库存调整流水、清零批次余量并将主单改为“已取消”。回算时按商品找流水编号最大的有效采购入库，排除本次冲销的单据。同一秒入账按流水编号区分先后。售罄属于正常消耗，售罄的有效批次仍可提供参考进价。

#### 已有库升级

暂停采购和销售，备份目标库及 `SHOW CREATE PROCEDURE sp_cancel_purchase_order` 的结果，并记录该过程的定义者、SQL 模式和单独授权。执行下方只读查询。如果有有效明细缺少入库流水，先核对该批次再继续。

```sql
SELECT d.purchase_no, d.product_code
FROM purchase_order_detail d
JOIN purchase_order po ON po.purchase_no=d.purchase_no
WHERE po.status='已入库' AND NOT EXISTS (
  SELECT 1 FROM stock_transaction t
  WHERE t.reference_no=d.purchase_no
    AND t.product_code=d.product_code
    AND t.transaction_type='采购入库'
);
```

在目标库中用空库初始化脚本内的 `CREATE PROCEDURE sp_cancel_purchase_order` 整段替换当前过程，沿用原定义者和 SQL 模式，按备份恢复单独授权。使用 MySQL 客户端时以 `DELIMITER $$` 执行 `DROP PROCEDURE sp_cancel_purchase_order$$` 和新过程定义，再恢复 `DELIMITER ;`。过程定义变更会隐式提交，创建失败时立即重建备份里的原过程。

把下面的 `UPDATE` 改成 `SELECT p.product_code, p.purchase_price, COALESCE(...) AS expected FROM product p` 可先核对旧价格和新价格。确认差异后，在独立事务中回填并复查结果，确认无误后提交。

```sql
START TRANSACTION;
UPDATE product p
SET p.purchase_price=COALESCE((
  SELECT d.unit_cost
  FROM stock_transaction receipt
  JOIN purchase_order po ON po.purchase_no=receipt.reference_no
  JOIN purchase_order_detail d
    ON d.purchase_no=po.purchase_no AND d.product_code=receipt.product_code
  WHERE receipt.product_code=p.product_code
    AND receipt.transaction_type='采购入库'
    AND po.status='已入库'
  ORDER BY receipt.transaction_id DESC LIMIT 1
),0.00);
-- 核对后执行 COMMIT，结果异常执行 ROLLBACK。
```

### 5.4 销售汇总口径

| 过程 | 日期口径 | 订单数 |
| --- | --- | --- |
| `sp_sales_summary` | 按原销售日期统计区间内订单截至查询时的净销售额和净毛利。 | 仍有净销量的销售单去重计数。 |
| `sp_sales_period_summary` | 按实际发生日期累计原始销售与当期退货，用于交班和月结。 | 统计区间内发生销售的单号去重数。仅有退货的期间仍可出现负销售额。 |

两个过程接收包含首尾日期的 `DATE` 参数，返回 `order_count`、`total_sales` 和 `gross_profit`。日期为空或起始日大于结束日会报错。例如 11 月销售、12 月退货，原单报表会扣减 11 月净额，发生期报表则将退款计入 12 月。

## 6. 初始化、授权与验证

1. 确认 `retail_inventory` 尚未创建或为空。需要演示数据时选 [`retail_inventory.sql`](retail_inventory.sql)，需要空结构时选 [`retail_inventory_init.sql`](retail_inventory_init.sql)。两份脚本都包含员工账号、操作记录和相同的工作台触发器。
2. 使用 MySQL Workbench 或 MySQL 客户端执行所选脚本，并保持遇错停止。如果提示 `retail_inventory_must_be_empty`，目标库中已有对象，请按下方升级说明处理。
3. 按实际库名应用 SQL 末尾的角色授权示例。业务角色只需查询指定视图、执行相应业务过程及插入开单所需列。应通过列级权限限制普通开单写入历史日期、库存、已退数量和单据状态。报表过程的执行权限按岗位另行授予。

在项目的 `database` 目录下用 Windows 命令提示符执行，按提示输入数据库密码。

```bat
mysql --default-character-set=utf8mb4 -u root -p < retail_inventory.sql
```

初始化后执行 `SHOW CREATE TABLE retail_inventory.employee_account;` 和 `SELECT COUNT(*) FROM retail_inventory.employee_account;`。初始账号数应为 0。基础验收核对大小写变体登录名的唯一性、员工外键、角色取值、初始启停和会话版本约束。数据库验收结果见 [检查与测试报告](../docs/CHECKS.md)。

### 已有数据库升级与检查

已有库先备份，再核对 `employee`、`employee_account`、`purchase_order`、`sales_refund` 及相关存储过程与当前项目兼容。若只缺员工账号表，在确认 `employee` 主键和排序规则兼容后执行 `CREATE TABLE employee_account` 段。

在已连接到目标实例的 MySQL 客户端检查工作台对象。

```sql
USE retail_inventory;
SHOW TABLES LIKE 'workbench_operation';
SELECT TRIGGER_NAME, EVENT_OBJECT_TABLE, ACTION_TIMING, EVENT_MANIPULATION
FROM information_schema.TRIGGERS
WHERE TRIGGER_SCHEMA = DATABASE()
  AND TRIGGER_NAME IN ('trg_workbench_purchase_status', 'trg_workbench_refund')
ORDER BY TRIGGER_NAME;
```

应查到一张表，以及 `purchase_order` 上的 `AFTER UPDATE` 和 `sales_refund` 上的 `AFTER INSERT` 两个触发器。首次安装后 `SELECT COUNT(*) FROM workbench_operation;` 应为 0，已有操作的库会保留历史行。

若旧库缺少工作台对象，可从 [空库版 SQL](retail_inventory_init.sql) 提取缺失对象的定义。选中目标库后，先补建缺少的 `workbench_operation` 表，再补建缺少的触发器。单独执行触发器定义时，在其前面执行 `DELIMITER $$`，在最后的 `END$$` 后执行 `DELIMITER ;`。完整初始化脚本只适用于空库。

若发现旧库已有同名对象但定义可能不同，先用 `SHOW CREATE TABLE` 和 `SHOW CREATE TRIGGER` 核对。补齐后重复上述检查，再从工作台按原操作编号查询办理结果。

### 注册唯一店长

两份正式初始化脚本都会创建空的员工账号表。导入后，在 Workbench 打开 [店长注册 SQL](retail_inventory_create_manager.sql)，按文件顶部说明生成 Werkzeug 密码哈希，填写员工姓名、登录名和哈希，再执行整个脚本。员工姓名由部署者填写，例如 `SET @manager_name = '张三';`，岗位名称为「店长」，应用账号角色为 `manager`。脚本使用工号 `MGR001`，在一个事务内创建账号和对应员工档案。员工账号表已有记录时停止。离线预览使用 HTML 内置的陈店长账号和初始样例。

`uq_employee_account_single_manager` 只限制店长行，采购员和收银员可以有多名。保护触发器约束店长注册入口、岗位、启用状态及绑定员工的在职状态。店长账号保留原登录名及工号。

### 样例重放与核对

脚本先准备采购批次，再按销售时间、销售单号和商品编码逐笔重放销售。样例采购的入库时间沿用样例提供的业务时间。普通业务单使用数据库当前时间，授权示例只开放开单所需列。

MySQL 8.0.46 的空库导入测试得到 70 个商品、24 张采购单、120 行采购明细、60 张销售单、168 行销售明细、169 条批次分配和 288 条库存流水。70 个商品的主表库存、流水净额及已入库批次余量全部对平，各销售明细的净销量与批次净分配量也全部对平。验收还覆盖了跨批次退货、跨月报表、并发销售最后一件库存、同一退货请求并发重试和业务角色授权。


## 会员余额与成交金额

- `member_level` 以等级名称为主键，`discount_bps` 表示标准售价乘以该整数再除以 10000。普通为 9500，银卡为 9000，金卡为 8500。
- `sales_order` 保存 `payment_method`、`member_level_snapshot`、`discount_bps`。线下收款保存原价，实际折扣为 10000。历史销售默认线下收款，快照字段可空。`sales_order_detail.list_unit_price` 保存标准售价，`unit_price` 保存成交单价。退货及两种销售报表都按 `unit_price`。FIFO 分配与实际单位成本沿用原有逻辑。
- `member_balance_transaction` 关联客户、经办员工和来源。充值关联工作台操作编号，扣款关联销售单号，返还关联退货记录 ID。来源唯一。金额为带符号的 `DECIMAL(24,2)`，零金额成交或退货仅记录业务单据。可用下方查询核对余额。
- 余额退货需调用带请求编号和经办人的 `sp_refund_sales_order`。该过程在同一事务中恢复库存及批次、记退款金额、返还原客户余额并保存流水。结算快照触发器保护已成交订单的客户和支付数据。历史线下订单仍可使用 `sp_cancel_sales_order`。

```sql
SELECT c.customer_code, c.balance, COALESCE(SUM(t.amount), 0) AS ledger_balance
FROM customer c
LEFT JOIN member_balance_transaction t USING (customer_code)
GROUP BY c.customer_code, c.balance
HAVING c.balance <> ledger_balance;
```

新库可选用 [演示数据版](retail_inventory.sql) 或 [空业务版](retail_inventory_init.sql)。两份初始化脚本均已内置会员等级、客户手机号唯一索引、余额流水、销售结算快照和余额退款逻辑。仍需保留数据的旧库应先做完整备份，再按实际版本准备增量迁移并在隔离副本验证。初始化脚本适用于空库。
