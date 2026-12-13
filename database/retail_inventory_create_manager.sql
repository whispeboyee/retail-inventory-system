-- MySQL 8.0 | 为刚初始化的正式库创建唯一店长账号
-- 先执行 retail_inventory_init.sql 或 retail_inventory.sql，再在新 MySQL 连接中执行本文件。
-- 在 Workbench 中打开脚本，在编辑器里填好下面三个值，遇错停止并执行整个脚本。
-- 也可填写本地副本，在 Windows 命令提示符中执行
-- mysql --host=localhost --port=3306 --user=root --password --default-character-set=utf8mb4 < retail_inventory_create_manager.sql
-- 请勿提交填有真实密码哈希的脚本副本。
--
-- 在已安装 Flask 或 Werkzeug 3.x 的 Python 环境中交互生成密码哈希。
-- python -c "from getpass import getpass; from werkzeug.security import generate_password_hash; p = getpass('Password: '); print(generate_password_hash(p, method='scrypt:32768:8:1', salt_length=16)) if 8 <= len(p) <= 256 and p.strip() and p == getpass('Confirm password: ') else __import__('sys').exit('Use 8 to 256 characters and confirm the same password')"
-- 将输出的完整哈希填入 @manager_password_hash 的单引号内。

USE `retail_inventory`;
SET NAMES utf8mb4;

SET @manager_name = NULL; -- 填写员工姓名，例如 '张三'。岗位和应用权限由下方脚本设置。
SET @manager_username = NULL;
SET @manager_password_hash = NULL;

-- 清理先前因执行错误而留在库中的同名初始化过程。
DROP PROCEDURE IF EXISTS `sp_bootstrap_first_manager`;

DELIMITER $$
CREATE PROCEDURE `sp_bootstrap_first_manager`()
SQL SECURITY INVOKER
BEGIN
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    ROLLBACK;
    SET @retail_manager_bootstrap = NULL;
    RESIGNAL;
  END;

  SET @manager_name = TRIM(@manager_name);
  SET @manager_username = LOWER(TRIM(@manager_username));

  IF @manager_name IS NULL OR CHAR_LENGTH(@manager_name) NOT BETWEEN 1 AND 60 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '员工姓名须为 1 到 60 个字符';
  END IF;

  IF @manager_username IS NULL
      OR CHAR_LENGTH(@manager_username) NOT BETWEEN 1 AND 64
      OR REGEXP_LIKE(@manager_username, '[^a-z0-9._-]', 'c') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填写登录名，限 1 到 64 个 ASCII 字母、数字、点、下划线或连字符';
  END IF;

  IF @manager_password_hash IS NULL
      OR CHAR_LENGTH(@manager_password_hash) <> 162
      OR NOT REGEXP_LIKE(@manager_password_hash,
        '^scrypt:32768:8:1[$][A-Za-z0-9]{16}[$][a-f0-9]{128}$', 'c') THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填入脚本说明生成的完整 Werkzeug scrypt 密码哈希';
  END IF;

  START TRANSACTION;

  IF EXISTS (SELECT 1 FROM `employee_account`) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '员工账号表已有记录，禁止重复初始化店长';
  END IF;

  -- 首个店长使用固定员工编号。主键冲突时整笔事务回滚。
  INSERT INTO `employee` (`employee_code`, `employee_name`, `job_title`, `is_active`)
  VALUES ('MGR001', @manager_name, '店长', 1);

  SET @retail_manager_bootstrap = 1;
  INSERT INTO `employee_account` (`employee_code`, `username`, `password_hash`, `role`, `is_enabled`)
  VALUES ('MGR001', @manager_username, @manager_password_hash, 'manager', 1);
  SET @retail_manager_bootstrap = NULL;

  COMMIT;
END$$
DELIMITER ;

CALL `sp_bootstrap_first_manager`();
DROP PROCEDURE `sp_bootstrap_first_manager`;

SET @manager_name = NULL, @manager_username = NULL, @manager_password_hash = NULL;

SELECT e.`employee_code`, e.`employee_name`, a.`username`, a.`role`, a.`is_enabled`
FROM `employee` AS e
JOIN `employee_account` AS a USING (`employee_code`)
WHERE e.`employee_code` = 'MGR001';
