-- MySQL 8.0.46 单店进销存初始化及演示数据。
-- 适用于新库或 Workbench 已创建的空库。请以遇错停止模式执行（不要使用 --force）。
-- 已有库补账号时，备份并核对结构后，仅执行员工应用账号建表段。
-- 导入后执行 retail_inventory_create_manager.sql 创建唯一店长。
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
-- Dumping data for table `category`
--

INSERT INTO `category` VALUES ('CAT01','饮料','瓶装饮料及冲调饮品','2026-11-16 22:22:11'),('CAT02','零食','休闲食品','2026-11-16 22:22:11'),('CAT03','日用品','日常生活用品','2026-11-16 22:22:11'),('CAT04','粮油调味','粮油及厨房调味品','2026-11-16 22:22:11'),('CAT05','文具','办公与学习用品','2026-11-16 22:22:11'),('CAT06','乳制品','牛奶与乳品','2026-11-16 22:22:11');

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
-- Dumping data for table `customer`
--

INSERT INTO `customer` (customer_code,customer_name,phone,member_level,created_at) VALUES ('CUS001','王同学','13900000001','银卡','2026-11-16 22:22:11'),('CUS002','李同学','13900000002','普通','2026-11-16 22:22:11'),('CUS003','校园便利店客户','13900000003','金卡','2026-11-16 22:22:11'),('CUS004','赵老师','13900000004','银卡','2026-11-16 22:22:11'),('CUS005','周同学','13900000005','普通','2026-11-16 22:22:11'),('CUS006','陈同学','13900000006','金卡','2026-11-16 22:22:11'),('CUS007','行政办公室','13900000007','普通','2026-11-16 22:22:11'),('CUS008','刘同学','13900000008','银卡','2026-11-16 22:22:11');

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
-- Dumping data for table `employee`
--

INSERT INTO `employee` VALUES ('EMP001','陈店长','店长','13700000001','2025-03-01',1),('EMP002','周店员','销售员','13700000002','2025-06-15',1),('EMP003','吴店员','销售员','13700000003','2026-01-10',1);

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
-- Dumping data for table `supplier`
--

INSERT INTO `supplier` VALUES ('SUP01','华东食品供应商','张先生','13800000001','上海市','2026-11-16 22:22:11'),('SUP02','优品日用批发','李女士','13800000002','苏州市','2026-11-16 22:22:11'),('SUP03','校园文具配送','王先生','13800000003','杭州市','2026-11-16 22:22:11'),('SUP04','鲜乳供应链','赵女士','13800000004','无锡市','2026-11-16 22:22:11');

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
-- Dumping data for table `product`
--

INSERT INTO `product` VALUES ('P001','矿泉水','CAT01','SUP01',1.20,2.00,0,20,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P002','橙汁','CAT01','SUP01',2.50,4.00,0,10,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P003','薯片','CAT02','SUP01',3.00,5.00,0,8,'包','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P004','抽纸','CAT03','SUP02',4.00,6.50,0,6,'包','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P005','巧克力','CAT02','SUP01',5.00,8.00,0,5,'盒','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P006','绿茶','CAT01','SUP01',2.00,3.50,0,10,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P007','可乐','CAT01','SUP01',1.80,3.00,0,12,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P008','苏打水','CAT01','SUP01',1.60,3.00,0,8,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P009','咖啡饮料','CAT01','SUP01',3.20,5.50,0,6,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P010','酸梅汤','CAT01','SUP01',2.20,4.00,0,6,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P011','饼干','CAT02','SUP01',2.80,4.50,0,8,'包','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P012','牛肉干','CAT02','SUP01',8.00,12.00,0,5,'袋','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P013','坚果','CAT02','SUP01',9.00,14.00,0,5,'袋','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P014','方便面','CAT02','SUP01',2.50,4.00,0,12,'桶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P015','海苔','CAT02','SUP01',2.00,3.50,0,6,'包','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P016','洗手液','CAT03','SUP02',6.00,9.90,0,5,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P017','洗衣液','CAT03','SUP02',12.00,18.00,0,4,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P018','牙膏','CAT03','SUP02',5.00,8.50,0,5,'支','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P019','牙刷','CAT03','SUP02',2.00,4.00,0,8,'支','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P020','垃圾袋','CAT03','SUP02',3.00,5.00,0,8,'卷','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P021','洗洁精','CAT03','SUP02',5.00,8.00,0,5,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P022','毛巾','CAT03','SUP02',7.00,12.00,0,4,'条','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P023','电池','CAT03','SUP02',2.50,4.50,0,8,'对','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P024','纸巾','CAT03','SUP02',1.50,2.50,0,10,'包','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P025','大米','CAT04','SUP01',28.00,36.00,0,3,'袋','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P026','食用油','CAT04','SUP01',42.00,55.00,0,3,'桶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P027','酱油','CAT04','SUP01',6.00,9.00,0,4,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P028','醋','CAT04','SUP01',4.00,6.50,0,4,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P029','挂面','CAT04','SUP01',4.00,6.00,0,5,'袋','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P030','白糖','CAT04','SUP01',5.00,7.50,0,4,'袋','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P031','圆珠笔','CAT05','SUP03',0.80,1.50,0,10,'支','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P032','中性笔','CAT05','SUP03',1.20,2.50,0,10,'支','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P033','笔记本','CAT05','SUP03',3.00,5.00,0,8,'本','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P034','文件夹','CAT05','SUP03',2.50,4.50,0,6,'个','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P035','橡皮','CAT05','SUP03',0.50,1.00,0,10,'块','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P036','铅笔','CAT05','SUP03',0.60,1.20,0,10,'支','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P037','修正带','CAT05','SUP03',2.00,3.50,0,5,'个','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P038','尺子','CAT05','SUP03',1.00,2.00,0,6,'把','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P039','牛奶','CAT06','SUP04',2.50,3.80,0,12,'盒','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P040','酸奶','CAT06','SUP04',3.00,4.50,0,10,'杯','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P041','奶酪','CAT06','SUP04',5.00,8.00,0,4,'盒','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P042','奶粉','CAT06','SUP04',45.00,59.00,0,2,'罐','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P043','豆奶','CAT06','SUP04',2.00,3.50,0,8,'盒','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P044','乳酸菌饮料','CAT06','SUP04',2.20,4.00,0,8,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P045','能量饮料','CAT01','SUP01',3.50,6.00,0,6,'罐','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P046','果冻','CAT02','SUP01',1.50,2.50,0,8,'杯','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P047','爆米花','CAT02','SUP01',3.00,5.00,0,5,'桶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P048','口香糖','CAT02','SUP01',1.20,2.00,0,8,'盒','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P049','衣架','CAT03','SUP02',2.00,3.50,0,5,'个','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P050','保鲜膜','CAT03','SUP02',3.00,5.00,0,5,'卷','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P051','燕麦片','CAT04','SUP01',8.00,12.00,0,4,'袋','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P052','麦片','CAT04','SUP01',10.00,15.00,0,4,'盒','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P053','荧光笔','CAT05','SUP03',1.50,3.00,0,5,'支','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P054','胶水','CAT05','SUP03',1.20,2.50,0,5,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P055','打印纸','CAT05','SUP03',18.00,25.00,0,3,'包','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P056','黄油','CAT06','SUP04',8.00,12.00,0,3,'盒','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P057','淡奶油','CAT06','SUP04',12.00,18.00,0,3,'盒','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P058','纯净水','CAT01','SUP01',0.90,1.50,0,20,'瓶','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P059','薯条','CAT02','SUP01',3.50,6.00,0,5,'包','在售','2026-11-16 22:22:11','2026-11-16 22:22:11'),('P060','雨伞','CAT03','SUP02',12.00,19.90,0,3,'把','在售','2026-11-16 22:22:11','2026-11-16 22:22:11');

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
-- Dumping data for table `purchase_order`
--

INSERT INTO `purchase_order` VALUES ('PO20261101001','SUP01','EMP001','2026-11-01 09:00:00','2026-11-01 09:00:00','已入库','食品首批进货'),('PO20261101002','SUP02','EMP001','2026-11-01 09:15:00','2026-11-01 09:15:00','已入库','日用品进货'),('PO20261101003','SUP03','EMP001','2026-11-01 09:30:00','2026-11-01 09:30:00','已入库','文具进货'),('PO20261101004','SUP04','EMP001','2026-11-01 09:45:00','2026-11-01 09:45:00','已入库','乳制品进货');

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
-- Dumping data for table `purchase_order_detail`
--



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
-- Dumping data for table `sales_order`
--

INSERT INTO `sales_order` (sales_no,customer_code,employee_code,sales_date,status,remark) VALUES ('SO20261102001','CUS001','EMP002','2026-11-02 10:00:00','已完成','日常购物'),('SO20261103001','CUS002','EMP003','2026-11-03 11:20:00','已完成','日常购物'),('SO20261105001','CUS003','EMP002','2026-11-05 14:00:00','已完成','便利店补货'),('SO20261107001','CUS004','EMP003','2026-11-07 09:30:00','已完成','办公用品'),('SO20261109001','CUS005','EMP002','2026-11-09 16:10:00','已完成','日常购物'),('SO20261111001','CUS006','EMP003','2026-11-11 12:00:00','已完成','会员消费'),('SO20261113001','CUS007','EMP002','2026-11-13 15:45:00','已完成','办公室采购'),('SO20261115001','CUS008','EMP003','2026-11-15 10:30:00','已完成','日常购物'),('SO20261116001','CUS001','EMP002','2026-11-16 13:00:00','已完成','校园消费'),('SO20261118001','CUS003','EMP003','2026-11-18 17:20:00','已完成','便利店补货'),('SO20261120001','CUS004','EMP002','2026-11-20 11:10:00','已完成','日常购物'),('SO20261122001',NULL,'EMP003','2026-11-22 18:00:00','已完成','散客消费');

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
-- Dumping data for table `sales_order_detail`
--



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

--
-- Dumping data for table `stock_transaction`
--



-- =========================================================
-- 扩展数据集及单据冲销流程（MySQL 8.0）
-- 扩展后目标数量：分类10、供应商12、客户40、员工10、商品70，
-- 采购单24/明细120，销售单60/明细168；库存流水由触发器生成。
-- =========================================================

INSERT INTO category(category_code,category_name,description) VALUES
('CAT07','冷冻食品','冷冻速食与冰品'),('CAT08','个人护理','个护清洁用品'),
('CAT09','家居用品','家居收纳与小件'),('CAT10','烘焙用品','烘焙及厨房用品');

INSERT INTO supplier(supplier_code,supplier_name,contact_name,phone,address) VALUES
('SUP05','城市冷链配送','孙先生','13800000005','南京市'),('SUP06','清新个护商贸','郑女士','13800000006','苏州市'),
('SUP07','家居百货配送','冯先生','13800000007','嘉兴市'),('SUP08','烘焙原料直供','蒋女士','13800000008','上海市'),
('SUP09','零食优选批发','沈先生','13800000009','杭州市'),('SUP10','饮品经销中心','韩女士','13800000010','宁波市'),
('SUP11','办公用品供应','曹先生','13800000011','无锡市'),('SUP12','综合食品配送','许女士','13800000012','常州市');

DELIMITER $$
CREATE PROCEDURE sp_seed_more_customers()
BEGIN
  DECLARE i INT DEFAULT 9;
  WHILE i<=40 DO
    INSERT INTO customer(customer_code,customer_name,phone,member_level)
    VALUES(CONCAT('CUS',LPAD(i,3,'0')),CONCAT('示例客户',LPAD(i,2,'0')),
      CONCAT('139',LPAD(10000000+i,8,'0')),
      CASE MOD(i,3) WHEN 0 THEN '金卡' WHEN 1 THEN '普通' ELSE '银卡' END);
    SET i=i+1;
  END WHILE;
END$$

CREATE PROCEDURE sp_seed_more_employees()
BEGIN
  DECLARE i INT DEFAULT 4;
  WHILE i<=10 DO
    INSERT INTO employee(employee_code,employee_name,job_title,phone,hire_date)
    VALUES(CONCAT('EMP',LPAD(i,3,'0')),CONCAT('店员',LPAD(i,2,'0')),
      CASE WHEN MOD(i,4)=0 THEN '采购员' ELSE '销售员' END,
      CONCAT('137',LPAD(10000000+i,8,'0')),DATE_ADD('2025-01-01',INTERVAL i*17 DAY));
    SET i=i+1;
  END WHILE;
END$$
DELIMITER ;
CALL sp_seed_more_customers();
CALL sp_seed_more_employees();
DROP PROCEDURE sp_seed_more_customers;
DROP PROCEDURE sp_seed_more_employees;

INSERT INTO product(product_code,product_name,category_code,supplier_code,purchase_price,selling_price,stock_quantity,safety_stock,unit) VALUES
('P061','冰淇淋','CAT07','SUP05',4.00,7.00,0,6,'支'),('P062','速冻水饺','CAT07','SUP05',12.00,18.00,0,4,'袋'),
('P063','洗发水','CAT08','SUP06',15.00,22.00,0,4,'瓶'),('P064','护手霜','CAT08','SUP06',6.00,10.00,0,5,'支'),
('P065','收纳盒','CAT09','SUP07',8.00,13.00,0,3,'个'),('P066','厨房海绵','CAT09','SUP07',1.50,3.00,0,8,'个'),
('P067','烘焙面粉','CAT10','SUP08',6.00,9.00,0,4,'袋'),('P068','泡打粉','CAT10','SUP08',2.00,3.50,0,5,'盒'),
('P069','果汁软糖','CAT02','SUP09',3.00,5.00,0,6,'袋'),('P070','速溶咖啡','CAT01','SUP10',8.00,12.00,0,4,'盒');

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

CREATE PROCEDURE sp_seed_orders_and_details()
BEGIN
  DECLARE i INT DEFAULT 5;
  DECLARE j INT;
  DECLARE v_no VARCHAR(40);
  DECLARE v_product_code VARCHAR(40);
  DECLARE v_supplier_code VARCHAR(20);
  DECLARE v_cost DECIMAL(10,2);
  DECLARE v_price DECIMAL(10,2);
  DECLARE v_qty INT;
  DECLARE v_done BOOLEAN DEFAULT FALSE;
  DECLARE c_sales CURSOR FOR
    SELECT d.sales_no,d.product_code,d.quantity,d.unit_price,d.unit_cost
    FROM seed_sales_detail d JOIN sales_order so ON so.sales_no=d.sales_no
    ORDER BY so.sales_date,d.sales_no,d.product_code;
  CREATE TEMPORARY TABLE seed_sales_detail LIKE sales_order_detail;
  INSERT INTO seed_sales_detail (sales_no,product_code,quantity,unit_price,unit_cost) VALUES ('SO20261102001','P006',2,3.50,2.00),('SO20261102001','P013',2,14.00,9.00),('SO20261103001','P011',3,4.50,2.80),('SO20261103001','P018',3,8.50,5.00),('SO20261105001','P016',4,9.90,6.00),('SO20261105001','P023',1,4.50,2.50),('SO20261107001','P021',1,8.00,5.00),('SO20261107001','P028',2,6.50,4.00),('SO20261109001','P026',2,55.00,42.00),('SO20261109001','P033',3,5.00,3.00),('SO20261111001','P031',3,1.50,0.80),('SO20261111001','P038',1,2.00,1.00),('SO20261113001','P036',4,1.20,0.60),('SO20261113001','P043',2,3.50,2.00),('SO20261115001','P041',1,8.00,5.00),('SO20261115001','P048',3,2.00,1.20),('SO20261116001','P046',2,2.50,1.50),('SO20261116001','P053',1,3.00,1.50),('SO20261118001','P051',3,12.00,8.00),('SO20261118001','P058',2,1.50,0.90),('SO20261120001','P003',3,5.00,3.00),('SO20261120001','P056',4,12.00,8.00),('SO20261122001','P001',1,2.00,1.20),('SO20261122001','P008',1,3.00,1.60);
  INSERT INTO `purchase_order_detail` (purchase_no,product_code,quantity,unit_cost) VALUES ('PO20261101001','P001',30,1.20),('PO20261101001','P002',30,2.50),('PO20261101001','P003',30,3.00),('PO20261101001','P005',30,5.00),('PO20261101001','P006',30,2.00),('PO20261101001','P007',30,1.80),('PO20261101001','P008',30,1.60),('PO20261101001','P009',30,3.20),('PO20261101001','P010',30,2.20),('PO20261101001','P011',30,2.80),('PO20261101001','P012',30,8.00),('PO20261101001','P013',30,9.00),('PO20261101001','P014',30,2.50),('PO20261101001','P015',30,2.00),('PO20261101001','P025',30,28.00),('PO20261101001','P026',30,42.00),('PO20261101001','P027',30,6.00),('PO20261101001','P028',30,4.00),('PO20261101001','P029',30,4.00),('PO20261101001','P030',30,5.00),('PO20261101001','P045',30,3.50),('PO20261101001','P046',30,1.50),('PO20261101001','P047',30,3.00),('PO20261101001','P048',30,1.20),('PO20261101001','P051',30,8.00),('PO20261101001','P052',30,10.00),('PO20261101001','P058',30,0.90),('PO20261101001','P059',30,3.50),('PO20261101002','P004',30,4.00),('PO20261101002','P016',30,6.00),('PO20261101002','P017',30,12.00),('PO20261101002','P018',30,5.00),('PO20261101002','P019',30,2.00),('PO20261101002','P020',30,3.00),('PO20261101002','P021',30,5.00),('PO20261101002','P022',30,7.00),('PO20261101002','P023',30,2.50),('PO20261101002','P024',30,1.50),('PO20261101002','P049',30,2.00),('PO20261101002','P050',30,3.00),('PO20261101002','P060',30,12.00),('PO20261101003','P031',30,0.80),('PO20261101003','P032',30,1.20),('PO20261101003','P033',30,3.00),('PO20261101003','P034',30,2.50),('PO20261101003','P035',30,0.50),('PO20261101003','P036',30,0.60),('PO20261101003','P037',30,2.00),('PO20261101003','P038',30,1.00),('PO20261101003','P053',30,1.50),('PO20261101003','P054',30,1.20),('PO20261101003','P055',30,18.00),('PO20261101004','P039',30,2.50),('PO20261101004','P040',30,3.00),('PO20261101004','P041',30,5.00),('PO20261101004','P042',30,45.00),('PO20261101004','P043',30,2.00),('PO20261101004','P044',30,2.20),('PO20261101004','P056',30,8.00),('PO20261101004','P057',30,12.00);
  -- 增加20张采购单、60条采购明细，使总量为24单/120条明细。
  WHILE i<=24 DO
    SET v_no=CONCAT('PO202611',LPAD(i,5,'0'));
    SET v_supplier_code=CONCAT('SUP',LPAD(1+MOD(i-1,12),2,'0'));
    INSERT INTO purchase_order(purchase_no,supplier_code,employee_code,purchase_date,received_at,status,remark)
      VALUES(v_no,v_supplier_code,CONCAT('EMP',LPAD(1+MOD(i-1,10),3,'0')),
        DATE_ADD('2026-10-01 09:00:00',INTERVAL i DAY),
        DATE_ADD('2026-10-01 09:00:00',INTERVAL i DAY),'已入库','扩展样例采购');
    SET j=0;
    WHILE j<3 DO
      SET v_product_code=CONCAT('P',LPAD(1+MOD(i*7+j*13,70),3,'0'));
      SET v_qty=12+MOD(i+j,9);
      SELECT purchase_price INTO v_cost FROM product WHERE product_code=v_product_code;
      INSERT INTO purchase_order_detail(purchase_no,product_code,quantity,unit_cost)
        VALUES(v_no,v_product_code,v_qty,v_cost);
      SET j=j+1;
    END WHILE;
    SET i=i+1;
  END WHILE;

  -- 增加48张销售单、144条销售明细，使销售数据达到60单/168行。
  SET i=13;
  WHILE i<=60 DO
    SET v_no=CONCAT('SO2026',LPAD(i,5,'0'));
    INSERT INTO sales_order(sales_no,customer_code,employee_code,sales_date,status,remark)
      VALUES(v_no,CONCAT('CUS',LPAD(1+MOD(i*7,40),3,'0')),
        CONCAT('EMP',LPAD(1+MOD(i*3,10),3,'0')),
        DATE_ADD('2026-10-01 10:00:00',INTERVAL i DAY),'已完成','扩展样例销售');
    SET j=0;
    WHILE j<3 DO
      SET v_product_code=CONCAT('P',LPAD(1+MOD(i*7+j*13,70),3,'0'));
      SET v_qty=1+MOD(i+j,3);
      SELECT selling_price,purchase_price INTO v_price,v_cost FROM product WHERE product_code=v_product_code;
      INSERT INTO seed_sales_detail(sales_no,product_code,quantity,unit_price,unit_cost)
        VALUES(v_no,v_product_code,v_qty,v_price,v_cost);
      SET j=j+1;
    END WHILE;
    SET i=i+1;
  END WHILE;
  OPEN c_sales;
  replay_sales: LOOP
    BEGIN
      DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done=TRUE;
      FETCH c_sales INTO v_no,v_product_code,v_qty,v_price,v_cost;
    END;
    IF v_done THEN LEAVE replay_sales; END IF;
    INSERT INTO sales_order_detail(sales_no,product_code,quantity,unit_price,unit_cost)
      VALUES(v_no,v_product_code,v_qty,v_price,v_cost);
  END LOOP;
  CLOSE c_sales;
  DROP TEMPORARY TABLE seed_sales_detail;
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

CALL sp_seed_orders_and_details();
DROP PROCEDURE sp_seed_orders_and_details;

-- 样例进货单价只用于生成演示单据；从未入库的商品没有参考进价。
UPDATE product p SET p.purchase_price=0.00
WHERE p.purchase_price<>0.00 AND NOT EXISTS (
  SELECT 1 FROM purchase_order_detail d JOIN purchase_order po ON po.purchase_no=d.purchase_no
  WHERE d.product_code=p.product_code AND po.status='已入库'
);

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
-- 普通开单使用数据库当前时间。受控的历史样例已按销售时间重放。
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

-- 业务操作示例（默认不执行）。
-- 部分退货：商品编码和数量按位置一一对应，逗号分隔。
-- CALL sp_cancel_sales_order('SO20261102001','P006,P013','1,2');
-- 整单全额退货：CALL sp_cancel_sales_order('SO20261102001',NULL,NULL);
-- CALL sp_cancel_purchase_order('PO20261100005');
-- 待入库采购确认。先创建待入库单和明细，再调用。
-- INSERT INTO purchase_order(purchase_no,supplier_code,employee_code) VALUES('PO-DEMO','SUP01','EMP001');
-- INSERT INTO purchase_order_detail(purchase_no,product_code,quantity,unit_cost) VALUES('PO-DEMO','P001',10,1.20);
-- CALL sp_receive_purchase_order('PO-DEMO');
-- CALL sp_refund_sales_order('SO20261102001','P006,P013','1,2','REF-001','EMP002');
-- 退款过程原子地更新销售单状态、退款量、库存、FIFO批次余量及库存调整流水。

-- 扩展后的数据量检查
SELECT 'category' table_name,COUNT(*) row_count FROM category
UNION ALL SELECT 'supplier',COUNT(*) FROM supplier
UNION ALL SELECT 'customer',COUNT(*) FROM customer
UNION ALL SELECT 'employee',COUNT(*) FROM employee
UNION ALL SELECT 'employee_account',COUNT(*) FROM employee_account
UNION ALL SELECT 'product',COUNT(*) FROM product
UNION ALL SELECT 'purchase_order',COUNT(*) FROM purchase_order
UNION ALL SELECT 'purchase_order_detail',COUNT(*) FROM purchase_order_detail
UNION ALL SELECT 'sales_order',COUNT(*) FROM sales_order
UNION ALL SELECT 'sales_order_detail',COUNT(*) FROM sales_order_detail
UNION ALL SELECT 'stock_transaction',COUNT(*) FROM stock_transaction
UNION ALL SELECT 'sales_order_detail_batch',COUNT(*) FROM sales_order_detail_batch
UNION ALL SELECT 'sales_refund',COUNT(*) FROM sales_refund;
