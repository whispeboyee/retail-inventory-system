-- MySQL 8.0 单店进销存空库初始化脚本。
-- 在新实例或同名空库中执行。遇到错误时停止导入，mysql 客户端请勿使用 --force。
-- Windows 命令提示符中，在本文件所在目录运行
-- mysql --host=localhost --port=3306 --user=root --password --default-character-set=utf8mb4 < retail_inventory_init.sql
-- 导入后业务数据为空，会员等级含默认配置。首次登录前执行 retail_inventory_create_manager.sql。
-- 已含工作台操作记录及触发器。已有库补齐缺失对象的方法见 mysql_8_0.md。
CREATE DATABASE IF NOT EXISTS `retail_inventory`
  DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE `retail_inventory`;
SET NAMES utf8mb4;

-- 先检查已有对象。临时表中的唯一键冲突会在写入任何业务表前终止导入。
SET @retail_inventory_has_objects = (
  EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = DATABASE())
  OR EXISTS (SELECT 1 FROM information_schema.routines WHERE routine_schema = DATABASE())
  OR EXISTS (SELECT 1 FROM information_schema.events WHERE event_schema = DATABASE())
);
CREATE TEMPORARY TABLE `retail_inventory_import_guard` (
  `marker` tinyint NOT NULL,
  UNIQUE KEY `retail_inventory_must_be_empty` (`marker`)
);
INSERT INTO `retail_inventory_import_guard` VALUES (1);
INSERT INTO `retail_inventory_import_guard`
  SELECT 1 WHERE @retail_inventory_has_objects;
DROP TEMPORARY TABLE `retail_inventory_import_guard`;
ALTER DATABASE `retail_inventory`
  DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;

--
-- Table structure for table `category`
--

CREATE TABLE `category` (
  `category_code` varchar(20) NOT NULL,
  `category_name` varchar(60) NOT NULL,
  `description` varchar(255) DEFAULT NULL,
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`category_code`),
  UNIQUE KEY `category_name` (`category_name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Table structure for table `customer`
--

CREATE TABLE member_level (
  member_level VARCHAR(10) NOT NULL PRIMARY KEY,
  discount_bps SMALLINT UNSIGNED NOT NULL,
  CONSTRAINT chk_member_discount CHECK (discount_bps BETWEEN 1 AND 10000)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

INSERT INTO member_level(member_level,discount_bps) VALUES ('普通',9500),('银卡',9000),('金卡',8500);

CREATE TABLE `customer` (
  `customer_code` varchar(20) NOT NULL,
  `customer_name` varchar(100) NOT NULL,
  `phone` varchar(30) CHARACTER SET ascii COLLATE ascii_bin DEFAULT NULL,
  `member_level` varchar(10) NOT NULL DEFAULT '普通',
  balance DECIMAL(24,2) NOT NULL DEFAULT 0,
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`customer_code`),
  UNIQUE KEY uq_customer_phone (phone),
  CONSTRAINT fk_customer_member_level FOREIGN KEY (member_level) REFERENCES member_level(member_level),
  CONSTRAINT chk_customer_balance CHECK (balance>=0),
  KEY `idx_customer_name` (`customer_name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Table structure for table `employee`
--

CREATE TABLE `employee` (
  `employee_code` varchar(20) NOT NULL,
  `employee_name` varchar(60) NOT NULL,
  `job_title` varchar(60) DEFAULT NULL,
  `phone` varchar(30) DEFAULT NULL,
  `hire_date` date DEFAULT NULL,
  `is_active` tinyint(1) NOT NULL DEFAULT '1',
  PRIMARY KEY (`employee_code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- 员工应用账号（已有兼容库仅补账号时使用此 CREATE TABLE 段）
--

CREATE TABLE `employee_account` (
  `employee_code` varchar(20) NOT NULL,
  `username` varchar(64) CHARACTER SET ascii COLLATE ascii_general_ci NOT NULL,
  `password_hash` varchar(255) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `role` enum('manager', 'buyer', 'cashier') NOT NULL,
  `is_enabled` tinyint(1) NOT NULL DEFAULT 1,
  `auth_version` int unsigned NOT NULL DEFAULT 1,
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`employee_code`),
  UNIQUE KEY `uq_employee_account_username` (`username`),
  UNIQUE KEY uq_employee_account_single_manager ((CASE WHEN role='manager' THEN 1 ELSE NULL END)),
  CONSTRAINT `fk_employee_account_employee` FOREIGN KEY (`employee_code`)
    REFERENCES `employee` (`employee_code`) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CONSTRAINT `chk_employee_account_username` CHECK (CHAR_LENGTH(TRIM(`username`)) > 0),
  CONSTRAINT `chk_employee_account_hash` CHECK (CHAR_LENGTH(TRIM(`password_hash`)) > 0),
  CONSTRAINT `chk_employee_account_role` CHECK (`role` IN ('manager', 'buyer', 'cashier')),
  CONSTRAINT `chk_employee_account_enabled` CHECK (`is_enabled` IN (0, 1)),
  CONSTRAINT `chk_employee_account_version` CHECK (`auth_version` > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Table structure for table `supplier`
--

CREATE TABLE `supplier` (
  `supplier_code` varchar(20) NOT NULL,
  `supplier_name` varchar(120) NOT NULL,
  `contact_name` varchar(60) DEFAULT NULL,
  `phone` varchar(30) DEFAULT NULL,
  `address` varchar(255) DEFAULT NULL,
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`supplier_code`),
  KEY `idx_supplier_name` (`supplier_name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Table structure for table `product`
--

CREATE TABLE `product` (
  `product_code` varchar(40) NOT NULL,
  `product_name` varchar(120) NOT NULL,
  `category_code` varchar(20) NOT NULL,
  `supplier_code` varchar(20) DEFAULT NULL,
  `purchase_price` decimal(10,2) NOT NULL DEFAULT '0.00',
  `selling_price` decimal(10,2) NOT NULL DEFAULT '0.00',
  `stock_quantity` int NOT NULL DEFAULT '0',
  `safety_stock` int NOT NULL DEFAULT '5',
  `unit` varchar(20) NOT NULL DEFAULT '件',
  `status` enum('在售','停售') NOT NULL DEFAULT '在售',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (`product_code`),
  KEY `idx_product_name` (`product_name`),
  KEY `idx_product_category` (`category_code`),
  KEY `idx_product_supplier` (`supplier_code`),
  CONSTRAINT `fk_product_category` FOREIGN KEY (`category_code`) REFERENCES `category` (`category_code`),
  CONSTRAINT `fk_product_supplier` FOREIGN KEY (`supplier_code`) REFERENCES `supplier` (`supplier_code`),
  CONSTRAINT `chk_product_purchase_price` CHECK ((`purchase_price` >= 0)),
  CONSTRAINT `chk_product_safety_stock` CHECK ((`safety_stock` >= 0)),
  CONSTRAINT `chk_product_selling_price` CHECK ((`selling_price` >= 0)),
  CONSTRAINT `chk_product_stock` CHECK ((`stock_quantity` >= 0))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Table structure for table `purchase_order`
--

CREATE TABLE `purchase_order` (
  `purchase_no` varchar(40) NOT NULL,
  `supplier_code` varchar(20) NOT NULL,
  `employee_code` varchar(20) NOT NULL,
  purchase_date DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  received_at DATETIME DEFAULT NULL,
  `status` enum('待入库','已入库','已取消') NOT NULL DEFAULT '待入库',
  `remark` varchar(255) DEFAULT NULL,
  PRIMARY KEY (`purchase_no`),
  KEY `employee_code` (`employee_code`),
  KEY `idx_purchase_date` (`purchase_date`),
  KEY `idx_purchase_supplier_date` (`supplier_code`,`purchase_date`),
  CONSTRAINT `purchase_order_ibfk_1` FOREIGN KEY (`supplier_code`) REFERENCES `supplier` (`supplier_code`),
  CONSTRAINT `purchase_order_ibfk_2` FOREIGN KEY (`employee_code`) REFERENCES `employee` (`employee_code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Table structure for table `purchase_order_detail`
--

CREATE TABLE `purchase_order_detail` (
  `purchase_no` varchar(40) NOT NULL,
  `product_code` varchar(40) NOT NULL,
  quantity INT NOT NULL,
  remaining_quantity INT NOT NULL DEFAULT 0,
  unit_cost DECIMAL(10,2) NOT NULL,
  CONSTRAINT chk_remaining_quantity CHECK (remaining_quantity BETWEEN 0 AND quantity),
  PRIMARY KEY (`purchase_no`,`product_code`),
  KEY `idx_pdetail_product` (`product_code`),
  CONSTRAINT `purchase_order_detail_ibfk_1` FOREIGN KEY (`purchase_no`) REFERENCES `purchase_order` (`purchase_no`),
  CONSTRAINT `purchase_order_detail_ibfk_2` FOREIGN KEY (`product_code`) REFERENCES `product` (`product_code`),
  CONSTRAINT `chk_pdetail_cost` CHECK ((`unit_cost` >= 0)),
  CONSTRAINT `chk_pdetail_quantity` CHECK ((`quantity` > 0))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Table structure for table `sales_order`
--

CREATE TABLE `sales_order` (
  `sales_no` varchar(40) NOT NULL,
  `customer_code` varchar(20) DEFAULT NULL,
  `employee_code` varchar(20) NOT NULL,
  `sales_date` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `status` enum('已完成','部分退款','已取消') NOT NULL DEFAULT '已完成',
  `remark` varchar(255) DEFAULT NULL,
  payment_method ENUM('offline','balance') NOT NULL DEFAULT 'offline',
  member_level_snapshot VARCHAR(10) DEFAULT NULL,
  discount_bps SMALLINT UNSIGNED DEFAULT NULL,
  PRIMARY KEY (`sales_no`),
  KEY `employee_code` (`employee_code`),
  KEY `idx_sales_date` (`sales_date`),
  KEY `idx_sales_customer_date` (`customer_code`,`sales_date`),
  CONSTRAINT chk_sale_payment CHECK (payment_method='offline' OR
    (customer_code IS NOT NULL AND member_level_snapshot IS NOT NULL AND discount_bps IS NOT NULL)),
  CONSTRAINT chk_sale_discount CHECK (discount_bps IS NULL OR
    (discount_bps BETWEEN 1 AND 10000 AND (payment_method='balance' OR discount_bps=10000))),
  CONSTRAINT `sales_order_ibfk_1` FOREIGN KEY (`customer_code`) REFERENCES `customer` (`customer_code`),
  CONSTRAINT `sales_order_ibfk_2` FOREIGN KEY (`employee_code`) REFERENCES `employee` (`employee_code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Table structure for table `sales_order_detail`
--

CREATE TABLE `sales_order_detail` (
  `sales_no` varchar(40) NOT NULL,
  `product_code` varchar(40) NOT NULL,
  quantity INT NOT NULL,
  refunded_quantity INT NOT NULL DEFAULT 0,
  unit_price DECIMAL(10,2) NOT NULL,
  list_unit_price DECIMAL(10,2) DEFAULT NULL,
  CONSTRAINT chk_refunded_quantity CHECK (refunded_quantity BETWEEN 0 AND quantity),
  `unit_cost` decimal(10,2) NOT NULL COMMENT '销售时成本快照，用于历史毛利分析',
  PRIMARY KEY (`sales_no`,`product_code`),
  KEY `idx_sdetail_product` (`product_code`),
  CONSTRAINT `sales_order_detail_ibfk_1` FOREIGN KEY (`sales_no`) REFERENCES `sales_order` (`sales_no`),
  CONSTRAINT `sales_order_detail_ibfk_2` FOREIGN KEY (`product_code`) REFERENCES `product` (`product_code`),
  CONSTRAINT `chk_sdetail_cost` CHECK ((`unit_cost` >= 0)),
  CONSTRAINT `chk_sdetail_price` CHECK ((`unit_price` >= 0)),
  CONSTRAINT chk_sale_list_price CHECK (list_unit_price IS NULL OR list_unit_price>=unit_price),
  CONSTRAINT `chk_sdetail_quantity` CHECK ((`quantity` > 0))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

--
-- Table structure for table `stock_transaction`
--

CREATE TABLE sales_refund (
  refund_id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  request_no VARBINARY(64) DEFAULT NULL UNIQUE,
  sales_no VARCHAR(40) NOT NULL,
  employee_code VARCHAR(20) DEFAULT NULL,
  product_codes TEXT,
  quantities TEXT,
  occurred_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (sales_no) REFERENCES sales_order(sales_no),
  FOREIGN KEY (employee_code) REFERENCES employee(employee_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- 门店工作台操作记录，供写入去重及按原操作编号查询办理结果。
CREATE TABLE workbench_operation (
  operation_id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL PRIMARY KEY,
  employee_code VARCHAR(20) NOT NULL,
  action ENUM('创建采购单','确认入库','取消采购','整单冲销','销售开单','原单退货','会员充值') NOT NULL,
  source_no VARCHAR(40) NOT NULL,
  request_hash CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  status ENUM('处理中','成功','失败') NOT NULL DEFAULT '处理中',
  occurred_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  message VARCHAR(255) DEFAULT NULL,
  KEY idx_workbench_source (source_no, occurred_at),
  FOREIGN KEY (employee_code) REFERENCES employee(employee_code)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE member_balance_transaction (
  entry_id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
  customer_code VARCHAR(20) NOT NULL,
  employee_code VARCHAR(20) NOT NULL,
  entry_type ENUM('recharge','payment','refund') NOT NULL,
  amount DECIMAL(24,2) NOT NULL,
  balance_after DECIMAL(24,2) NOT NULL,
  operation_id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin DEFAULT NULL UNIQUE,
  sales_no VARCHAR(40) DEFAULT NULL UNIQUE,
  refund_id BIGINT DEFAULT NULL UNIQUE,
  occurred_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  KEY idx_member_balance_customer (customer_code,entry_id),
  FOREIGN KEY (customer_code) REFERENCES customer(customer_code),
  FOREIGN KEY (employee_code) REFERENCES employee(employee_code),
  FOREIGN KEY (operation_id) REFERENCES workbench_operation(operation_id),
  FOREIGN KEY (sales_no) REFERENCES sales_order(sales_no),
  FOREIGN KEY (refund_id) REFERENCES sales_refund(refund_id),
  CONSTRAINT chk_member_balance_entry CHECK (balance_after>=0 AND (
    (entry_type='recharge' AND amount>0 AND operation_id IS NOT NULL AND sales_no IS NULL AND refund_id IS NULL)
    OR (entry_type='payment' AND amount<0 AND operation_id IS NULL AND sales_no IS NOT NULL AND refund_id IS NULL)
    OR (entry_type='refund' AND amount>0 AND operation_id IS NULL AND sales_no IS NULL AND refund_id IS NOT NULL)))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE stock_transaction (
  `transaction_id` bigint NOT NULL AUTO_INCREMENT,
  `product_code` varchar(40) NOT NULL,
  `transaction_type` enum('采购入库','销售出库','库存调整') NOT NULL,
  `quantity_change` int NOT NULL,
  `reference_no` varchar(40) DEFAULT NULL,
  `transaction_time` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  remark VARCHAR(255) DEFAULT NULL,
  recorded_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  refund_id BIGINT DEFAULT NULL,
  refund_amount DECIMAL(20,2) DEFAULT NULL,
  reversed_cost DECIMAL(20,2) DEFAULT NULL,
  PRIMARY KEY (transaction_id),
  UNIQUE KEY uq_stock_refund_product (refund_id,product_code),
  KEY idx_stock_transaction_time (transaction_time),
  CONSTRAINT fk_stock_refund FOREIGN KEY (refund_id) REFERENCES sales_refund(refund_id),
  CHECK ((refund_id IS NULL AND refund_amount IS NULL AND reversed_cost IS NULL)
    OR (refund_id IS NOT NULL AND refund_amount IS NOT NULL AND reversed_cost IS NOT NULL
      AND refund_amount>=0 AND reversed_cost>=0 AND quantity_change>0 AND transaction_type='库存调整')),
  KEY `idx_stock_product_time` (`product_code`,`transaction_time`),
  KEY `idx_stock_reference` (`reference_no`),
  CONSTRAINT `stock_transaction_ibfk_1` FOREIGN KEY (`product_code`) REFERENCES `product` (`product_code`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;


-- 采购、销售、退货和库存业务对象

CREATE TABLE sales_order_detail_batch (
  sales_no VARCHAR(40) NOT NULL,
  product_code VARCHAR(40) NOT NULL,
  purchase_no VARCHAR(40) NOT NULL,
  allocated_quantity INT NOT NULL,
  returned_quantity INT NOT NULL DEFAULT 0,
  unit_cost DECIMAL(10,2) NOT NULL,
  PRIMARY KEY(sales_no,product_code,purchase_no),
  FOREIGN KEY(sales_no,product_code) REFERENCES sales_order_detail(sales_no,product_code),
  FOREIGN KEY(purchase_no,product_code) REFERENCES purchase_order_detail(purchase_no,product_code),
  CHECK(allocated_quantity>0), CHECK(returned_quantity>=0 AND returned_quantity<=allocated_quantity),
  CHECK(unit_cost>=0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

-- 新增采购/销售触发器：明细写入时更新库存并生成库存流水。
DELIMITER $$
-- 店长由初始化脚本创建。数据库保护其唯一身份和启用状态。
CREATE TRIGGER trg_manager_account_insert BEFORE INSERT ON employee_account
FOR EACH ROW
BEGIN
  IF NEW.role='manager' THEN
    IF COALESCE(@retail_manager_bootstrap,0)<>1 THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='店长账号须由初始化脚本创建';
    END IF;
    IF NEW.is_enabled<>1 OR NOT EXISTS (
      SELECT 1 FROM employee WHERE employee_code=NEW.employee_code AND is_active=1
    ) THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='店长账号必须绑定在职员工并保持启用';
    END IF;
  END IF;
END$$

CREATE TRIGGER trg_manager_account_update BEFORE UPDATE ON employee_account
FOR EACH ROW
BEGIN
  IF (OLD.role<>'manager' AND NEW.role='manager') OR (
    OLD.role='manager' AND (NEW.role<>'manager' OR NEW.is_enabled<>1
      OR BINARY NEW.username<>BINARY OLD.username OR BINARY NEW.employee_code<>BINARY OLD.employee_code)
  ) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='店长账号不可改派、改名或停用';
  END IF;
END$$

CREATE TRIGGER trg_manager_account_delete BEFORE DELETE ON employee_account
FOR EACH ROW
BEGIN
  IF OLD.role='manager' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='店长账号不可删除';
  END IF;
END$$

CREATE TRIGGER trg_manager_employee_update BEFORE UPDATE ON employee
FOR EACH ROW
BEGIN
  IF NEW.is_active<>1 AND EXISTS (
    SELECT 1 FROM employee_account WHERE employee_code=OLD.employee_code AND role='manager'
  ) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='店长的员工档案必须保持在职';
  END IF;
END$$

CREATE TRIGGER trg_purchase_order_before_insert BEFORE INSERT ON purchase_order
FOR EACH ROW BEGIN
  IF NEW.status='已入库' THEN
    SET NEW.received_at=COALESCE(NEW.received_at,CURRENT_TIMESTAMP);
    IF NEW.received_at<NEW.purchase_date THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='入库时间不能早于采购时间';
    END IF;
  ELSE
    SET NEW.received_at=NULL;
  END IF;
END$$

CREATE TRIGGER trg_sales_order_payment_snapshot BEFORE UPDATE ON sales_order
FOR EACH ROW BEGIN
  IF NEW.payment_method<>OLD.payment_method OR NOT (NEW.discount_bps <=> OLD.discount_bps)
     OR NOT (NEW.member_level_snapshot <=> OLD.member_level_snapshot)
     OR (OLD.discount_bps IS NOT NULL AND NOT (NEW.customer_code <=> OLD.customer_code)) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='已成交销售单的客户和结算快照不可修改';
  END IF;
END$$

CREATE TRIGGER trg_sales_order_before_insert BEFORE INSERT ON sales_order
FOR EACH ROW BEGIN
  IF NOT EXISTS(SELECT 1 FROM employee WHERE employee_code=NEW.employee_code AND is_active=1) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='在职员工才能创建销售单';
  END IF;
END$$

CREATE TRIGGER trg_purchase_order_employee BEFORE INSERT ON purchase_order
FOR EACH ROW BEGIN
  IF NOT EXISTS(SELECT 1 FROM employee WHERE employee_code=NEW.employee_code AND is_active=1) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='在职员工才能创建采购单';
  END IF;
END$$

CREATE TRIGGER trg_purchase_detail_before_insert BEFORE INSERT ON purchase_order_detail
FOR EACH ROW BEGIN
  DECLARE v_status VARCHAR(10);
  SELECT status INTO v_status FROM purchase_order WHERE purchase_no=NEW.purchase_no FOR UPDATE;
  IF v_status IS NULL OR v_status='已取消' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='采购单不存在或已经取消';
  END IF;
  SET NEW.remaining_quantity=IF(v_status='已入库',NEW.quantity,0);
END$$

CREATE TRIGGER trg_purchase_detail_after_insert AFTER INSERT ON purchase_order_detail
FOR EACH ROW BEGIN
  DECLARE v_status VARCHAR(10);
  DECLARE v_purchase_time DATETIME;
  SELECT status,received_at INTO v_status,v_purchase_time
    FROM purchase_order WHERE purchase_no=NEW.purchase_no;
  IF v_status='已入库' THEN
    UPDATE product SET stock_quantity=stock_quantity+NEW.quantity,purchase_price=NEW.unit_cost
      WHERE product_code=NEW.product_code;
    INSERT INTO stock_transaction(product_code,transaction_type,quantity_change,reference_no,transaction_time,remark)
      VALUES(NEW.product_code,'采购入库',NEW.quantity,NEW.purchase_no,v_purchase_time,'采购明细入库');
  END IF;
END$$

CREATE TRIGGER trg_sales_detail_before_insert BEFORE INSERT ON sales_order_detail
FOR EACH ROW BEGIN
  DECLARE v_stock INT;
  DECLARE v_status VARCHAR(10);
  DECLARE v_product_status VARCHAR(10);
  SELECT status INTO v_status FROM sales_order WHERE sales_no=NEW.sales_no FOR UPDATE;
  SELECT stock_quantity,status INTO v_stock,v_product_status FROM product
    WHERE product_code=NEW.product_code FOR UPDATE;
  IF NEW.refunded_quantity<>0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='新增销售明细的已退数量必须为零';
  ELSEIF v_product_status IS NULL OR v_product_status<>'在售' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='商品不存在或已停售';
  ELSEIF v_status IS NULL OR v_status<>'已完成' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='销售单未完成，不能新增销售明细';
  ELSEIF v_stock<NEW.quantity THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='库存不足，不能完成销售';
  END IF;
END$$

CREATE TRIGGER trg_sales_detail_after_insert AFTER INSERT ON sales_order_detail
FOR EACH ROW BEGIN
  DECLARE v_sales_time DATETIME;
  DECLARE v_left INT;
  DECLARE v_batch_qty INT;
  DECLARE v_take INT;
  DECLARE v_purchase_no VARCHAR(40);
  DECLARE v_cost DECIMAL(10,2);
  SELECT sales_date INTO v_sales_time FROM sales_order WHERE sales_no=NEW.sales_no;
  UPDATE product SET stock_quantity=stock_quantity-NEW.quantity WHERE product_code=NEW.product_code;
  INSERT INTO stock_transaction(product_code,transaction_type,quantity_change,reference_no,transaction_time,remark)
    VALUES(NEW.product_code,'销售出库',-NEW.quantity,NEW.sales_no,v_sales_time,'销售明细出库');
  SET v_left=NEW.quantity;
  WHILE v_left>0 DO
    SET v_purchase_no=NULL;
    SELECT pod.purchase_no,pod.remaining_quantity,pod.unit_cost
      INTO v_purchase_no,v_batch_qty,v_cost
    FROM purchase_order_detail pod JOIN purchase_order po ON po.purchase_no=pod.purchase_no
    WHERE pod.product_code=NEW.product_code AND pod.remaining_quantity>0 AND po.status='已入库'
      AND po.received_at<=v_sales_time
    ORDER BY po.received_at,pod.purchase_no LIMIT 1 FOR UPDATE;
    IF v_purchase_no IS NULL THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='销售时点可用采购批次不足';
    END IF;
    SET v_take=LEAST(v_left,v_batch_qty);
    UPDATE purchase_order_detail SET remaining_quantity=remaining_quantity-v_take
      WHERE purchase_no=v_purchase_no AND product_code=NEW.product_code;
    INSERT INTO sales_order_detail_batch(sales_no,product_code,purchase_no,allocated_quantity,unit_cost)
      VALUES(NEW.sales_no,NEW.product_code,v_purchase_no,v_take,v_cost);
    SET v_left=v_left-v_take;
  END WHILE;
END$$

CREATE TRIGGER trg_sales_detail_before_update BEFORE UPDATE ON sales_order_detail
FOR EACH ROW BEGIN
  IF NEW.sales_no<>OLD.sales_no OR NEW.product_code<>OLD.product_code
     OR NEW.quantity<>OLD.quantity OR NEW.unit_price<>OLD.unit_price OR NEW.unit_cost<>OLD.unit_cost
     OR NOT (NEW.list_unit_price <=> OLD.list_unit_price) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='已过账销售明细只能通过退货冲销';
  END IF;
END$$

CREATE TRIGGER trg_purchase_detail_before_update BEFORE UPDATE ON purchase_order_detail
FOR EACH ROW BEGIN
  IF (NEW.purchase_no<>OLD.purchase_no OR NEW.product_code<>OLD.product_code
      OR NEW.quantity<>OLD.quantity OR NEW.unit_cost<>OLD.unit_cost)
     AND EXISTS(SELECT 1 FROM purchase_order WHERE purchase_no=OLD.purchase_no AND status<>'待入库') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='已过账或已取消的采购明细不可修改';
  END IF;
END$$

CREATE TRIGGER trg_purchase_detail_before_delete BEFORE DELETE ON purchase_order_detail
FOR EACH ROW BEGIN
  IF EXISTS(SELECT 1 FROM purchase_order WHERE purchase_no=OLD.purchase_no AND status<>'待入库') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='已过账或已取消的采购明细不可删除';
  END IF;
END$$

CREATE TRIGGER trg_stock_transaction_before_update BEFORE UPDATE ON stock_transaction
FOR EACH ROW
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='库存流水只能追加'$$

CREATE TRIGGER trg_stock_transaction_before_delete BEFORE DELETE ON stock_transaction
FOR EACH ROW
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='库存流水只能追加'$$

-- 工作台由 Flask 设置会话变量，触发器在业务事务内确认过账结果。
CREATE TRIGGER trg_workbench_purchase_status AFTER UPDATE ON purchase_order
FOR EACH ROW
BEGIN
  IF @workbench_operation IS NOT NULL AND NEW.status<>OLD.status THEN
    UPDATE workbench_operation o JOIN employee_account a ON a.employee_code=o.employee_code
      JOIN employee e ON e.employee_code=o.employee_code
      SET o.status='成功', o.occurred_at=CURRENT_TIMESTAMP
      WHERE o.operation_id=@workbench_operation AND o.source_no=NEW.purchase_no AND o.status='处理中'
        AND e.is_active=1 AND a.is_enabled=1 AND a.auth_version=@workbench_auth_version
        AND (a.role='manager' OR (a.role='buyer' AND OLD.status='待入库'))
        AND ((o.action='确认入库' AND OLD.status='待入库' AND NEW.status='已入库')
          OR (o.action='取消采购' AND OLD.status='待入库' AND NEW.status='已取消')
          OR (o.action='整单冲销' AND OLD.status='已入库' AND NEW.status='已取消'));
    IF ROW_COUNT()<>1 THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='采购单状态或经办人权限已变化，请重新查询';
    END IF;
  END IF;
END$$

CREATE TRIGGER trg_workbench_refund AFTER INSERT ON sales_refund
FOR EACH ROW
BEGIN
  IF @workbench_operation IS NOT NULL THEN
    UPDATE workbench_operation o JOIN employee_account a ON a.employee_code=o.employee_code
      JOIN employee e ON e.employee_code=o.employee_code
      SET o.status='成功', o.occurred_at=CURRENT_TIMESTAMP
      WHERE o.operation_id=@workbench_operation AND o.operation_id=NEW.request_no
        AND o.source_no=NEW.sales_no AND o.employee_code=NEW.employee_code
        AND o.action='原单退货' AND o.status='处理中'
        AND e.is_active=1 AND a.is_enabled=1 AND a.auth_version=@workbench_auth_version
        AND a.role IN ('manager','cashier');
    IF ROW_COUNT()<>1 THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='退货请求编号或经办人权限已变化，请重新查询';
    END IF;
  END IF;
END$$

CREATE PROCEDURE sp_refund_sales_order_internal(
  IN p_sales_no VARCHAR(40),
  IN p_product_codes TEXT,
  IN p_quantities TEXT,
  IN p_request_no VARBINARY(64),
  IN p_employee_code VARCHAR(20)
)
refund: BEGIN
  DECLARE v_status VARCHAR(10);
  DECLARE v_payment_method VARCHAR(10);
  DECLARE v_customer_code VARCHAR(20);
  DECLARE v_balance DECIMAL(24,2);
  DECLARE v_credit DECIMAL(24,2) DEFAULT 0;
  DECLARE v_exists INT DEFAULT 0;
  DECLARE v_i INT DEFAULT 0;
  DECLARE v_j INT DEFAULT 0;
  DECLARE v_item_count INT DEFAULT 0;
  DECLARE v_product_code VARCHAR(40);
  DECLARE v_codes TEXT;
  DECLARE v_qty_list TEXT;
  DECLARE v_code_text TEXT;
  DECLARE v_qty_text TEXT;
  DECLARE v_refund_id BIGINT;
  DECLARE v_saved_order VARCHAR(40);
  DECLARE v_saved_employee VARCHAR(20);
  DECLARE v_saved_codes TEXT;
  DECLARE v_saved_quantities TEXT;
  DECLARE v_occurred_at DATETIME;
  DECLARE v_unit_price DECIMAL(10,2);
  DECLARE v_batch_cost DECIMAL(10,2);
  DECLARE v_reversed_cost DECIMAL(20,2);
  DECLARE v_token_count INT DEFAULT 0;
  DECLARE v_json_qty JSON;
  DECLARE v_purchase_no VARCHAR(40);
  DECLARE v_qty INT;
  DECLARE v_remaining INT;
  DECLARE v_items JSON;
  DECLARE v_return_left INT;
  DECLARE v_batch_left INT;
  DECLARE v_take INT;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
  START TRANSACTION;
  SELECT status,payment_method,customer_code INTO v_status,v_payment_method,v_customer_code
    FROM sales_order WHERE sales_no=p_sales_no FOR UPDATE;
  IF v_status IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='销售单不存在'; END IF;
  SET v_codes=NULLIF(TRIM(p_product_codes),'');
  SET v_qty_list=NULLIF(TRIM(p_quantities),'');
  IF p_request_no IS NOT NULL THEN
    SELECT refund_id,sales_no,employee_code,product_codes,quantities
      INTO v_refund_id,v_saved_order,v_saved_employee,v_saved_codes,v_saved_quantities
      FROM sales_refund WHERE request_no=p_request_no;
    IF v_refund_id IS NOT NULL THEN
      IF v_saved_order<>p_sales_no OR v_saved_employee<>p_employee_code
         OR NOT (CAST(v_saved_codes AS BINARY) <=> CAST(v_codes AS BINARY))
         OR NOT (CAST(v_saved_quantities AS BINARY) <=> CAST(v_qty_list AS BINARY)) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='退货请求编号已用于不同请求';
      END IF;
      COMMIT;
      LEAVE refund;
    END IF;
    IF NOT EXISTS(SELECT 1 FROM employee WHERE employee_code=p_employee_code AND is_active=1) THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='退货需由在职员工办理';
    END IF;
  END IF;
  IF v_status NOT IN ('已完成','部分退款') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='只有已完成或部分退款的销售单可以冲销';
  END IF;
  IF v_payment_method='balance' THEN
    IF p_request_no IS NULL OR p_employee_code IS NULL THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='余额订单需使用带请求编号和经办人的退货入口';
    END IF;
  END IF;
  IF (v_codes IS NULL OR v_codes='') AND (v_qty_list IS NULL OR v_qty_list='') THEN
    SELECT JSON_ARRAYAGG(JSON_OBJECT('product_code',product_code,'quantity',quantity-refunded_quantity))
      INTO v_items FROM sales_order_detail
      WHERE sales_no=p_sales_no AND quantity>refunded_quantity;
    IF v_items IS NULL THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='销售单没有可退明细';
    END IF;
  ELSEIF LEFT(v_codes,1)='[' AND v_qty_list IS NULL THEN
    IF NOT JSON_VALID(v_codes) THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='退货明细须为有效的 JSON 数组';
    END IF;
    SET v_items=CAST(v_codes AS JSON);
    IF JSON_TYPE(v_items)<>'ARRAY' OR JSON_LENGTH(v_items)=0 THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='退货明细数组不能为空';
    END IF;
  ELSEIF v_codes IS NULL OR v_codes='' OR v_qty_list IS NULL OR v_qty_list='' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='商品编码列表和数量列表必须同时提供，整单退款时两者都传 NULL';
  ELSEIF v_codes NOT REGEXP '^[A-Za-z0-9_-]+(,[A-Za-z0-9_-]+)*$'
      OR v_qty_list NOT REGEXP '^[0-9]+(,[0-9]+)*$' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='请用逗号分隔商品编码和正整数数量';
  ELSEIF 1+CHAR_LENGTH(v_codes)-CHAR_LENGTH(REPLACE(v_codes,',',''))
      <> 1+CHAR_LENGTH(v_qty_list)-CHAR_LENGTH(REPLACE(v_qty_list,',','')) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='商品编码数量与退款数量项数不一致';
  ELSE
    SET v_token_count=1+CHAR_LENGTH(v_codes)-CHAR_LENGTH(REPLACE(v_codes,',',''));
    SET v_i=1;
    SET v_items=JSON_ARRAY();
    WHILE v_i<=v_token_count DO
      SET v_code_text=SUBSTRING_INDEX(SUBSTRING_INDEX(v_codes,',',v_i),',',-1);
      SET v_qty_text=TRIM(LEADING '0' FROM SUBSTRING_INDEX(SUBSTRING_INDEX(v_qty_list,',',v_i),',',-1));
      IF CHAR_LENGTH(v_code_text)>40 OR CHAR_LENGTH(v_qty_text) NOT BETWEEN 1 AND 10 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='商品编码过长或退货数量超出范围';
      END IF;
      IF CAST(v_qty_text AS UNSIGNED)>2147483647 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='退货数量超出范围';
      END IF;
      SET v_items=JSON_ARRAY_APPEND(v_items,'$',JSON_OBJECT('product_code',v_code_text,'quantity',CAST(v_qty_text AS UNSIGNED)));
      SET v_i=v_i+1;
    END WHILE;
  END IF;
  SET v_i=0;
  SET v_item_count=JSON_LENGTH(v_items);
  SET v_occurred_at=CURRENT_TIMESTAMP;
  INSERT INTO sales_refund(request_no,sales_no,employee_code,product_codes,quantities,occurred_at)
    VALUES(p_request_no,p_sales_no,p_employee_code,v_codes,v_qty_list,v_occurred_at);
  SET v_refund_id=LAST_INSERT_ID();
  IF v_payment_method='balance' THEN
    SELECT balance INTO v_balance FROM customer WHERE customer_code=v_customer_code FOR UPDATE;
  END IF;
  WHILE v_i<v_item_count DO
    SET v_code_text=JSON_UNQUOTE(JSON_EXTRACT(v_items,CONCAT('$[',v_i,'].product_code')));
    SET v_json_qty=JSON_EXTRACT(v_items,CONCAT('$[',v_i,'].quantity'));
    IF COALESCE(JSON_TYPE(JSON_EXTRACT(v_items,CONCAT('$[',v_i,'].product_code'))),'')<>'STRING'
       OR CHAR_LENGTH(v_code_text) NOT BETWEEN 1 AND 40
       OR COALESCE(JSON_TYPE(v_json_qty),'') NOT IN ('INTEGER','UNSIGNED INTEGER')
       OR JSON_UNQUOTE(v_json_qty) NOT REGEXP '^[0-9]{1,10}$' THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='退款商品编码和正整数数量必填';
    END IF;
    SET v_product_code=v_code_text;
    IF CAST(JSON_UNQUOTE(v_json_qty) AS UNSIGNED)>2147483647 THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='退货数量超出范围';
    END IF;
    SET v_qty=CAST(JSON_UNQUOTE(v_json_qty) AS UNSIGNED);
    IF v_qty<=0 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='退款数量必须大于零'; END IF;
    SET v_j=0;
    WHILE v_j<v_i DO
      IF v_product_code COLLATE utf8mb4_0900_ai_ci =
         JSON_UNQUOTE(JSON_EXTRACT(v_items,CONCAT('$[',v_j,'].product_code'))) COLLATE utf8mb4_0900_ai_ci THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='退款明细中商品编码不能重复';
      END IF;
      SET v_j=v_j+1;
    END WHILE;
    SELECT COUNT(*) INTO v_exists FROM sales_order_detail
      WHERE sales_no=p_sales_no AND product_code=v_product_code;
    IF v_exists=0 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='商品不属于该销售单'; END IF;
    SELECT quantity-refunded_quantity,unit_price INTO v_remaining,v_unit_price FROM sales_order_detail
      WHERE sales_no=p_sales_no AND product_code=v_product_code FOR UPDATE;
    IF v_qty>v_remaining THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='退款数量超过该商品未退数量'; END IF;

    SET v_return_left=v_qty;
    SET v_reversed_cost=0;
    WHILE v_return_left>0 DO
      SET v_purchase_no=NULL;
      SELECT sdb.purchase_no,sdb.allocated_quantity-sdb.returned_quantity,sdb.unit_cost
        INTO v_purchase_no,v_batch_left,v_batch_cost
      FROM sales_order_detail_batch sdb JOIN purchase_order po ON po.purchase_no=sdb.purchase_no
      WHERE sdb.sales_no=p_sales_no AND sdb.product_code=v_product_code
        AND sdb.returned_quantity<sdb.allocated_quantity
        AND po.status='已入库'
      ORDER BY po.received_at,sdb.purchase_no LIMIT 1 FOR UPDATE;
      IF v_purchase_no IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='原销售批次不足，无法完成退货';
      END IF;
      SET v_take=LEAST(v_return_left,v_batch_left);
      UPDATE sales_order_detail_batch SET returned_quantity=returned_quantity+v_take
        WHERE sales_no=p_sales_no AND product_code=v_product_code AND purchase_no=v_purchase_no;
      UPDATE purchase_order_detail SET remaining_quantity=remaining_quantity+v_take
        WHERE purchase_no=v_purchase_no AND product_code=v_product_code;
      SET v_reversed_cost=v_reversed_cost+v_take*v_batch_cost;
      SET v_return_left=v_return_left-v_take;
    END WHILE;
    UPDATE sales_order_detail SET refunded_quantity=refunded_quantity+v_qty
      WHERE sales_no=p_sales_no AND product_code=v_product_code;
    UPDATE product SET stock_quantity=stock_quantity+v_qty WHERE product_code=v_product_code;
    INSERT INTO stock_transaction(product_code,transaction_type,quantity_change,reference_no,
                                  transaction_time,remark,refund_id,refund_amount,reversed_cost)
      VALUES(v_product_code,'库存调整',v_qty,p_sales_no,v_occurred_at,
             '销售退货冲销，按 FIFO 批次恢复',v_refund_id,v_qty*v_unit_price,v_reversed_cost);
    SET v_credit=v_credit+v_qty*v_unit_price;
    SET v_i=v_i+1;
  END WHILE;
  IF v_payment_method='balance' AND v_credit>0 THEN
    UPDATE customer SET balance=v_balance+v_credit WHERE customer_code=v_customer_code;
    INSERT INTO member_balance_transaction(customer_code,employee_code,entry_type,amount,balance_after,refund_id)
      VALUES(v_customer_code,p_employee_code,'refund',v_credit,v_balance+v_credit,v_refund_id);
  END IF;
  IF EXISTS(SELECT 1 FROM sales_order_detail WHERE sales_no=p_sales_no AND refunded_quantity<quantity) THEN
    UPDATE sales_order SET status='部分退款' WHERE sales_no=p_sales_no;
  ELSE
    UPDATE sales_order SET status='已取消' WHERE sales_no=p_sales_no;
  END IF;
  COMMIT;
END$$

-- 保留原调用方式。业务账号使用带请求编号与经办人的入口。
CREATE PROCEDURE sp_cancel_sales_order(
  IN p_sales_no VARCHAR(40), IN p_product_codes TEXT, IN p_quantities TEXT
)
BEGIN
  CALL sp_refund_sales_order_internal(p_sales_no,p_product_codes,p_quantities,NULL,NULL);
END$$

CREATE PROCEDURE sp_refund_sales_order(
  IN p_sales_no VARCHAR(40), IN p_product_codes TEXT, IN p_quantities TEXT,
  IN p_request_no VARBINARY(64), IN p_employee_code VARCHAR(20)
)
BEGIN
  IF p_request_no IS NULL OR OCTET_LENGTH(p_request_no)=0 OR p_employee_code IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='退货请求编号及经办人为必填项';
  END IF;
  CALL sp_refund_sales_order_internal(p_sales_no,p_product_codes,p_quantities,p_request_no,p_employee_code);
END$$

CREATE PROCEDURE sp_cancel_purchase_order(IN p_purchase_no VARCHAR(40))
BEGIN
  DECLARE v_status VARCHAR(10);
  DECLARE v_detail_count INT DEFAULT 0;
  DECLARE v_updated_count INT DEFAULT 0;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
  START TRANSACTION;
  SELECT status INTO v_status FROM purchase_order WHERE purchase_no=p_purchase_no FOR UPDATE;
  IF v_status IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='采购单不存在'; END IF;
  IF v_status='已取消' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='采购单已经取消'; END IF;
  IF v_status='待入库' THEN
    UPDATE purchase_order SET status='已取消' WHERE purchase_no=p_purchase_no;
  ELSE
    SELECT COUNT(*) INTO v_detail_count FROM purchase_order_detail WHERE purchase_no=p_purchase_no;
    IF EXISTS(SELECT 1 FROM purchase_order_detail
      WHERE purchase_no=p_purchase_no AND remaining_quantity<quantity) THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='该采购批次已有未退销售，不能取消采购单';
    END IF;
    UPDATE product p JOIN purchase_order_detail d ON d.product_code=p.product_code
      SET p.stock_quantity=p.stock_quantity-d.remaining_quantity,
          p.purchase_price=COALESCE((
            SELECT previous.unit_cost
            FROM stock_transaction receipt
            JOIN purchase_order po ON po.purchase_no=receipt.reference_no
            JOIN purchase_order_detail previous ON previous.purchase_no=po.purchase_no AND previous.product_code=receipt.product_code
            WHERE receipt.product_code=p.product_code AND receipt.transaction_type='采购入库'
              AND po.status='已入库' AND po.purchase_no<>p_purchase_no
            ORDER BY receipt.transaction_id DESC LIMIT 1 FOR SHARE
          ),0.00)
      WHERE d.purchase_no=p_purchase_no AND d.remaining_quantity=d.quantity AND p.stock_quantity>=d.remaining_quantity;
    SET v_updated_count=ROW_COUNT();
    IF v_updated_count<>v_detail_count THEN
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='当前库存不足以冲销采购入库';
    END IF;
    INSERT INTO stock_transaction(product_code,transaction_type,quantity_change,reference_no,remark)
      SELECT product_code,'库存调整',-remaining_quantity,p_purchase_no,'采购取消冲销，扣回入库库存'
      FROM purchase_order_detail WHERE purchase_no=p_purchase_no;
    UPDATE purchase_order_detail SET remaining_quantity=0 WHERE purchase_no=p_purchase_no;
    UPDATE purchase_order SET status='已取消' WHERE purchase_no=p_purchase_no;
  END IF;
  COMMIT;
END$$

CREATE PROCEDURE sp_receive_purchase_order(IN p_purchase_no VARCHAR(40))
BEGIN
  DECLARE v_status VARCHAR(10);
  DECLARE v_detail_count INT DEFAULT 0;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
  START TRANSACTION;
  SELECT status INTO v_status FROM purchase_order WHERE purchase_no=p_purchase_no FOR UPDATE;
  IF v_status IS NULL THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='采购单不存在'; END IF;
  IF v_status<>'待入库' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='只有待入库采购单可以确认入库'; END IF;
  SELECT COUNT(*) INTO v_detail_count FROM purchase_order_detail WHERE purchase_no=p_purchase_no;
  IF v_detail_count=0 THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='空采购单不能确认入库'; END IF;
  UPDATE purchase_order SET received_at=CURRENT_TIMESTAMP
    WHERE purchase_no=p_purchase_no AND purchase_date<=CURRENT_TIMESTAMP;
  IF NOT EXISTS(SELECT 1 FROM purchase_order WHERE purchase_no=p_purchase_no AND received_at IS NOT NULL) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='入库时间不能早于采购时间';
  END IF;
  UPDATE purchase_order_detail SET remaining_quantity=quantity WHERE purchase_no=p_purchase_no;
  UPDATE product p JOIN purchase_order_detail d ON d.product_code=p.product_code
    SET p.stock_quantity=p.stock_quantity+d.quantity,p.purchase_price=d.unit_cost
    WHERE d.purchase_no=p_purchase_no;
  INSERT INTO stock_transaction(product_code,transaction_type,quantity_change,reference_no,transaction_time,remark)
    SELECT d.product_code,'采购入库',d.quantity,p_purchase_no,po.received_at,'采购单确认入库'
    FROM purchase_order_detail d JOIN purchase_order po ON po.purchase_no=d.purchase_no
    WHERE d.purchase_no=p_purchase_no;
  UPDATE purchase_order SET status='已入库' WHERE purchase_no=p_purchase_no;
  COMMIT;
END$$
DELIMITER ;

CREATE VIEW v_inventory_alert AS
SELECT p.product_code,p.product_name,c.category_name,p.stock_quantity,p.safety_stock,
  CASE WHEN p.stock_quantity=0 THEN '缺货' ELSE '库存偏低' END AS stock_status
FROM product p JOIN category c ON c.category_code=p.category_code
WHERE p.status='在售' AND p.stock_quantity<=p.safety_stock;

-- 净销量视图按销售批次实际成本计算毛利；退款恢复原销售批次成本。
CREATE OR REPLACE VIEW v_sales_detail AS
SELECT so.sales_no,so.sales_date,e.employee_name,cu.customer_name,
  p.product_code,p.product_name,c.category_name,
  sod.quantity-sod.refunded_quantity AS net_quantity,
  sod.unit_price,
  COALESCE(SUM(sdb.allocated_quantity-sdb.returned_quantity),0) AS allocated_net_quantity,
  CASE WHEN SUM(sdb.allocated_quantity-sdb.returned_quantity)=sod.quantity-sod.refunded_quantity
    THEN SUM((sdb.allocated_quantity-sdb.returned_quantity)*sdb.unit_cost)
      / NULLIF(SUM(sdb.allocated_quantity-sdb.returned_quantity),0) END AS weighted_unit_cost,
  (sod.quantity-sod.refunded_quantity)*sod.unit_price AS sales_amount,
  CASE WHEN SUM(sdb.allocated_quantity-sdb.returned_quantity)=sod.quantity-sod.refunded_quantity
    THEN SUM((sdb.allocated_quantity-sdb.returned_quantity)*(sod.unit_price-sdb.unit_cost)) END AS gross_profit
FROM sales_order so
JOIN sales_order_detail sod ON sod.sales_no=so.sales_no
LEFT JOIN sales_order_detail_batch sdb ON sdb.sales_no=sod.sales_no AND sdb.product_code=sod.product_code
JOIN product p ON p.product_code=sod.product_code
JOIN category c ON c.category_code=p.category_code
JOIN employee e ON e.employee_code=so.employee_code
LEFT JOIN customer cu ON cu.customer_code=so.customer_code
WHERE so.status IN ('已完成','部分退款')
  AND (sod.quantity-sod.refunded_quantity)>0
GROUP BY so.sales_no,so.sales_date,e.employee_name,cu.customer_name,
  p.product_code,p.product_name,c.category_name,sod.quantity,sod.refunded_quantity,sod.unit_price;

DELIMITER $$
CREATE PROCEDURE sp_sales_summary(IN p_start_date DATE,IN p_end_date DATE)
BEGIN
  IF p_start_date IS NULL OR p_end_date IS NULL OR p_start_date>p_end_date THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='日期范围不正确';
  END IF;
  SELECT COUNT(DISTINCT sales_no) order_count,COALESCE(SUM(sales_amount),0) total_sales,
    COALESCE(SUM(gross_profit),0) gross_profit
  FROM v_sales_detail WHERE sales_date>=p_start_date
    AND (p_end_date='9999-12-31' OR sales_date<DATE_ADD(p_end_date,INTERVAL 1 DAY));
END$$
DELIMITER ;

-- 按实际事件日期提供交班、月结口径。原 sp_sales_summary 仍按原单日期计算当前净额。
CREATE OR REPLACE VIEW v_sales_period_event AS
SELECT so.sales_date AS event_time,so.sales_no,sod.product_code,'销售' AS event_type,
       sod.quantity AS quantity_change,sod.quantity*sod.unit_price AS sales_amount,
       CASE WHEN SUM(b.allocated_quantity)=sod.quantity
         THEN sod.quantity*sod.unit_price-SUM(b.allocated_quantity*b.unit_cost) END AS gross_profit,
       CONCAT('sale:',JSON_ARRAY(so.sales_no,sod.product_code)) AS event_id
FROM sales_order so
JOIN sales_order_detail sod ON sod.sales_no=so.sales_no
LEFT JOIN sales_order_detail_batch b ON b.sales_no=sod.sales_no AND b.product_code=sod.product_code
GROUP BY so.sales_date,so.sales_no,sod.product_code,sod.quantity,sod.unit_price
UNION ALL
SELECT t.transaction_time,r.sales_no,t.product_code,'退货',-t.quantity_change,-t.refund_amount,
       t.reversed_cost-t.refund_amount,CONCAT('refund:',t.transaction_id)
FROM stock_transaction t JOIN sales_refund r ON r.refund_id=t.refund_id;

DELIMITER $$
CREATE PROCEDURE sp_sales_period_summary(IN p_start_date DATE,IN p_end_date DATE)
BEGIN
  IF p_start_date IS NULL OR p_end_date IS NULL OR p_start_date>p_end_date THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='日期范围不正确';
  END IF;
  SELECT COUNT(DISTINCT CASE WHEN event_type='销售' THEN sales_no END) AS order_count,
         COALESCE(SUM(sales_amount),0) AS total_sales,
         COALESCE(SUM(gross_profit),0) AS gross_profit
  FROM v_sales_period_event WHERE event_time>=p_start_date
    AND (p_end_date='9999-12-31' OR event_time<DATE_ADD(p_end_date,INTERVAL 1 DAY));
END$$
DELIMITER ;

-- 部署时由管理员按实际 schema、角色和职责授权。示例以 retail_inventory 为库名。
-- 新业务角色仅授所列列级 INSERT、过程 EXECUTE 及所需视图 SELECT。
-- stock_quantity、已退数量、批次和流水不用向业务角色授权写入。
-- 普通开单使用数据库当前时间。
-- 多行开单把单头和明细放在同一个事务中。退货和采购状态过程自行管理事务，
-- 由调用方独立调用。遇死锁或锁等待超时，重试整笔业务。
-- 可重试的退货沿用同一请求编号、经办人和参数。
-- CREATE ROLE 'inventory_operator';
-- GRANT INSERT (sales_no,customer_code,employee_code,remark,payment_method,member_level_snapshot,discount_bps)
--   ON retail_inventory.sales_order TO 'inventory_operator';
-- GRANT INSERT (sales_no,product_code,quantity,unit_price,unit_cost,list_unit_price)
--   ON retail_inventory.sales_order_detail TO 'inventory_operator';
-- GRANT INSERT (purchase_no,supplier_code,employee_code,remark)
--   ON retail_inventory.purchase_order TO 'inventory_operator';
-- GRANT INSERT (purchase_no,product_code,quantity,unit_cost)
--   ON retail_inventory.purchase_order_detail TO 'inventory_operator';
-- GRANT EXECUTE ON PROCEDURE retail_inventory.sp_refund_sales_order TO 'inventory_operator';
-- GRANT EXECUTE ON PROCEDURE retail_inventory.sp_receive_purchase_order TO 'inventory_operator';
-- GRANT EXECUTE ON PROCEDURE retail_inventory.sp_cancel_purchase_order TO 'inventory_operator';
-- GRANT SELECT ON retail_inventory.v_inventory_alert TO 'inventory_operator';
-- GRANT SELECT ON retail_inventory.v_sales_detail TO 'inventory_operator';
