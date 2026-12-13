# 商店进销存管理系统

面向单店的中文进销存工作台。支持商品、分类、供应商、客户及员工档案，采购入库和冲销、销售开单与原单退货、会员余额支付、库存预警和对账、销售报表。应用有店长、采购员和收银员三个岗位。

Vue 提供工作台界面，Flask 提供登录和业务 API，MySQL 保存单据并处理 FIFO 批次、库存流水和事务。Vite 开发服务器将浏览器的同源 `/api` 请求转发给 Flask。

![员工登录](docs/screenshots/login.png)

![模拟数据工作台](docs/screenshots/overview.png)

## 1. 准备环境与下载项目

| 工具 | 本次环境 | 检查方法 |
| --- | --- | --- |
| MySQL Community Server | 8.0.46 | `mysql --version` 检查客户端，连接后运行 `SELECT VERSION();` 检查服务器 |
| MySQL Workbench（可选图形界面） | 本机安装 8.0.44，导入验收使用命令行客户端 | 打开「Help → About MySQL Workbench」 |
| Python | 3.13.5，后端验证用 Flask 3.1.3 | `python --version` |
| Node.js 和 npm | 24.17.0 和 11.13.0，前端锁定 Vue 3.5.26 和 Vite 7.3.0 | `node --version` 和 `npm --version` |

在 GitHub 仓库页面选择「Code → Download ZIP」，解压后打开含本 README 的目录。也可以在「Code」中复制 HTTPS 克隆地址，在 Windows 命令提示符执行 `git clone`，后面接上复制的地址。

下面的终端示例使用 **Windows 命令提示符（cmd）**。可在资源管理器打开项目目录，在地址栏输入 `cmd` 并回车。MySQL 命令找不到时，将命令中的 `mysql` 换成 MySQL 安装目录 `bin` 下 `mysql.exe` 的完整路径，并用双引号包住路径。

## 2. 初始化数据库

打开 Windows「服务」（运行 `services.msc`），确认自己安装的 MySQL 服务已启动。在 Workbench 用自己的 MySQL 账号连接，核对实例和端口。**仅在新实例或已确认没有任何表、视图、例程和事件的 `retail_inventory` 库中执行以下初始化。两种模式选一份完整脚本。** 两份脚本均会创建并选择 `retail_inventory`，也可以使用 Workbench 事先创建的同名空库。库名需要和 Flask 配置一致。

| 模式 | 完整脚本 | 导入后的数据 |
| --- | --- | --- |
| A · 模拟数据 | [retail_inventory.sql](database/retail_inventory.sql) | 70 个商品、24 张采购单、60 张销售单及关联库存数据 |
| B · 空业务库 | [retail_inventory_init.sql](database/retail_inventory_init.sql) | 预设普通、银卡和金卡三个会员等级，商品、客户、员工账号和单据为空 |

在 Workbench 选择「File → Open SQL Script」，打开所选脚本，启用遇错停止，再用工具栏执行整个脚本。查看下方 Action Output；如果执行中断，先记录第一条错误并检查目标库。DDL 可能已部分生效，重新验证应使用另一个新实例或已经确认的同名空库。看到 `retail_inventory_must_be_empty` 重复键错误时，说明目标库已有对象。

也可打开项目根目录的 cmd，进入 `database`，从下面两条导入命令中只执行所选模式对应的一条，按提示输入自己 MySQL 账号的密码。将 `root` 和端口替换为实际值。

```bat
cd database
```

模式 A

```bat
mysql --host=127.0.0.1 --port=3306 --user=root --password --default-character-set=utf8mb4 < retail_inventory.sql
```

模式 B

```bat
mysql --host=127.0.0.1 --port=3306 --user=root --password --default-character-set=utf8mb4 < retail_inventory_init.sql
```

两份脚本都应以遇错停止方式运行，命令行请勿加 `--force`。导入后在 Workbench 运行以下查询，确认包含 `employee_account`、`sales_order_detail_batch`、`v_inventory_alert` 和 `v_sales_period_event`，以及采购、退货、汇总过程。此时两种模式的员工应用账号数均应为 0。

```sql
SHOW FULL TABLES FROM retail_inventory;
SHOW TRIGGERS FROM retail_inventory;
SHOW PROCEDURE STATUS WHERE Db = 'retail_inventory';
SELECT COUNT(*) AS accounts FROM retail_inventory.employee_account;
SELECT COUNT(*) AS products FROM retail_inventory.product;
```

## 3. 安装 Flask 并配置连接

在项目根目录的新 cmd 中执行以下命令。以后从这个虚拟环境运行 Flask 或密码哈希命令。

```bat
copy .env.example .env
notepad .env
cd backend
python -m venv ..\.venv
..\.venv\Scripts\activate.bat
python -m pip install -r requirements.txt
python -c "import secrets; print(secrets.token_hex(32))"
```

若已有 `.env`，直接编辑。将最后一条命令的输出填入项目根目录 `.env` 的 `SECRET_KEY`，并填写自己的 `MYSQL_HOST`、`MYSQL_PORT`、`MYSQL_USER`、`MYSQL_PASSWORD`、`MYSQL_DATABASE`。本地 HTTP 保留 `SESSION_COOKIE_SECURE=0`。密码含空格或 `#` 时可以按 dotenv 格式用引号包住。把 `.env` 留在本机。

单机体验可使用自己的本地 MySQL 账号。部署使用独立的应用连接账号，权限应覆盖 Flask 实际使用的档案、库存、单据及报表查询和写入，以及所需过程的 `EXECUTE`。还需对 `purchase_order` 与 `sales_refund` 授予 `TRIGGER`，供 Flask 在采购过账及退货前查询工作台审计触发器。初始化账号需要完成建库和创建数据库对象，创建店长时还需例程管理与员工表读写权限。

## 4. 创建首个应用店长（两种模式均需要）

[retail_inventory_create_manager.sql](database/retail_inventory_create_manager.sql) 在导入任意一份初始化脚本之后使用。它向 `employee` 与 `employee_account` 写入固定工号 `MGR001` 的首个应用店长，并创建、调用、删除本次用的引导过程。该脚本所设的登录名和密码用于网页员工登录。

1. 在已激活虚拟环境的 cmd 中执行下方命令。输入并确认自己选的 8–256 字符的应用登录密码，复制终端输出的完整哈希。
2. 在 Workbench 打开店长脚本，只在编辑器中填写三个 `SET` 变量，给员工姓名、登录名和哈希加 SQL 单引号。登录名支持 1–64 个英文字母、数字、点、下划线或连字符，并会转为小写。姓名含单引号时用两个连续单引号转义。
3. 使用新的连接并启用遇错停止，执行整个脚本。结果应显示 `MGR001`、你填写的登录名和 `manager` 角色。账号表已有记录时会拒绝重复创建。模式 A 里的样例员工只是员工档案，登录使用这里创建的账号。
4. 执行完关闭编辑器。若需要命令行导入，把填写后的本地副本保存为 `database/retail_inventory_create_manager.local.sql`，再在 `database` 目录用前述 `mysql` 命令和 `< retail_inventory_create_manager.local.sql` 执行。

```bat
python -c "from getpass import getpass; from werkzeug.security import generate_password_hash; p = getpass('Password: '); print(generate_password_hash(p, method='scrypt:32768:8:1', salt_length=16)) if 8 <= len(p) <= 256 and p.strip() and p == getpass('Confirm password: ') else __import__('sys').exit('Use 8 to 256 characters and confirm the same password')"
```

以后如需修改店长密码，在 `backend` 的虚拟环境中执行以下命令，将 `my_manager` 换成实际登录名，并按提示输入新密码。修改后旧会话会失效。采购员和收银员的账号由店长在「员工账号」页面管理。

```bat
set "FLASK_SKIP_DOTENV=1"
python -m flask --app retail_inventory reset-manager-password my_manager
```

## 5. 启动 Flask 和 Vue

先在前面已激活虚拟环境的 `backend` 终端执行。应用自行读取项目根目录的 `.env`，下面的环境变量关闭 Flask CLI 的额外 dotenv 读取。

```bat
set "FLASK_SKIP_DOTENV=1"
python -m flask --app retail_inventory run --host 127.0.0.1 --port 5000
```

打开 `http://127.0.0.1:5000/api/health`，正常返回 `status: ok` 与 `database: connected`。接着在项目根目录另开一个 cmd。

```bat
cd frontend
npm ci
npm run dev -- --port 5173 --strictPort
```

打开 `http://127.0.0.1:5173/`，用第 4 步创建的账号登录。Vite 从 `frontend/vite.config.js` 读取代理配置，默认把 `/api` 转发到 `http://127.0.0.1:5000`。本机启动期间保持两个终端打开，结束时分别按 Ctrl+C。

本地也可以运行构建后的正式页面。保持 Flask 在运行，并在 `frontend` 执行以下命令，然后访问同一地址。

```bat
npm run build
npm exec -- vite preview --host 127.0.0.1 --port 5173 --strictPort --configLoader native
```

- 模式 A 可在「基础档案」「采购管理」「销售记录」「库存管理」查阅样例。样例成交日期为 2026 年 10–11 月，查报表时可选择对应日期。
- 模式 B 可先在「基础档案」新增分类、供应商和商品，再在采购页开单并确认入库，随后可销售和退货。
- 前端构建用 `npm run build`，产物位于 `frontend/dist/app`。静态部署时需要同源转发 `/api`。源码也保留可独立运行的离线演示 `npm run dev:demo` 和独立 HTML 构建 `npm run build:preview`。

## 常见问题

| 现象 | 处理 |
| --- | --- |
| MySQL 未启动或提示无法连接 | 在 Windows「服务」启动 MySQL，确认实际端口。先用 Workbench 或 MySQL 客户端测试同一账号和地址。 |
| `Access denied` | 核对 `.env` 中的 MySQL 用户名、密码和连接主机的授权。网页员工密码在店长脚本或应用内管理。 |
| `Unknown database` | 核对 `MYSQL_DATABASE` 和 SQL 中的库名。确认初始化脚本运行在当前 Flask 连接的 MySQL 实例。 |
| 提示数据表不存在 | 查看导入的第一条错误及 `SHOW FULL TABLES`，确认所选完整脚本已全部执行。 |
| 采购或退货提示缺少工作台迁移 | 核对初始化脚本已包含工作台触发器，并按第 3 节检查 Flask 的 MySQL 账号对相关表的 `TRIGGER` 权限。 |
| 重复执行 SQL 触发 `retail_inventory_must_be_empty` | 停止导入，保留现有库。要重新体验，从独立的新实例或已确认的同名空库开始。 |
| Flask 启动失败或健康检查返回 503 | 核对根目录 `.env` 文件名和 `SECRET_KEY`，确认数据库服务、端口、账号密码和库名，且已经完成初始化。 |
| Vue 无法访问 Flask | 分别打开 Flask 的 `/api/health` 和 `http://127.0.0.1:5173/api/health`。核对两个终端及代理目标。若 Flask 改用 5002，先在前端 cmd 执行 `set "API_PROXY_TARGET=http://127.0.0.1:5002"` 再重启 Vue。 |
| 5000 或 5173 端口占用 | 关闭自己启动并占用端口的服务，或调整 Flask 的 `--port` 与代理目标。Vue 换端口时同步更新浏览器地址。 |
| Python 或 Node.js 版本不兼容 | 用第 1 节的版本命令确认终端实际调用的版本，切换到表中的版本，再重新创建虚拟环境或运行 `npm ci`。Vite 的 Node.js 引擎要求为 20.19+（20.x）或 22.12+。 |
| 登录后跳回登录页 | 本地 HTTP 配置应为 `SESSION_COOKIE_SECURE=0`。使用同一个浏览器地址，并确认员工账号和档案都启用。 |

更多细节见 [检查与测试报告](docs/CHECKS.md)、[数据库手册](database/mysql_8_0.md)、[Flask API](docs/API.md) 和 [产品需求](docs/PRD.md)。
