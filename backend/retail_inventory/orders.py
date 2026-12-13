import hashlib
import json
import re
from contextlib import contextmanager
from decimal import Decimal, ROUND_HALF_UP
from uuid import uuid4

from flask import Blueprint, g, request, session
from pymysql import MySQLError

from . import db
from .api import ApiError, choice, integer, invalid, json_body, like_search, optional_date, page_query, price, status_filter, string, success
from .auth import require_roles
from .members import money_amount, recharge_receipt
from .operations import _conflict, _finish, _operation_id, _reserve


bp = Blueprint("orders", __name__)
PURCHASE_SOURCE = "purchase_order o JOIN supplier s USING(supplier_code) JOIN employee e USING(employee_code)"
PURCHASE_COLUMNS = """o.*, s.supplier_name, e.employee_name,
    (SELECT COALESCE(SUM(d.quantity*d.unit_cost),0) FROM purchase_order_detail d WHERE d.purchase_no=o.purchase_no) AS total"""
SALE_SOURCE = "sales_order o JOIN employee e USING(employee_code) LEFT JOIN customer c USING(customer_code)"
SALE_COLUMNS = """o.*, e.employee_name, COALESCE(c.customer_name,'散客') AS customer_name,
    (SELECT COALESCE(SUM(d.quantity*d.unit_price),0) FROM sales_order_detail d WHERE d.sales_no=o.sales_no) AS total"""
OP_SOURCE = "workbench_operation o JOIN employee e USING(employee_code)"
OP_COLUMNS = "o.operation_id,o.source_no,o.employee_code,e.employee_name,o.action,o.status,o.occurred_at,o.message"
PURCHASE_STATES = ("待入库", "已入库", "已取消")
SALE_STATES = ("已完成", "部分退款", "已取消")


def order_list(columns, source, time_column, search_columns, statuses):
    conditions, params = [], []
    keyword = like_search()
    if keyword:
        conditions.append("(" + " OR ".join(f"{field} LIKE %s ESCAPE '!'" for field in search_columns) + ")")
        params.extend([keyword] * len(search_columns))
    status = status_filter(statuses)
    if status:
        conditions.append("o.status=%s")
        params.append(status)
    start, end = (optional_date(request.args.get(key) or None, label) for key, label in
                  (("start_date", "开始日期"), ("end_date", "结束日期")))
    if start and end and start > end:
        raise invalid("开始日期不能晚于结束日期。")
    if start:
        conditions.append(f"o.{time_column}>=%s")
        params.append(start)
    if end:
        conditions.append(f"o.{time_column}<=%s")
        params.append(f"{end} 23:59:59")
    return success(page_query(columns, source, f"o.{time_column} DESC, {search_columns[0]} DESC", conditions, params))


def _order(columns, source, key, number):
    row = db.fetch_one(f"SELECT {columns} FROM {source} WHERE o.{key}=%s", (number,))
    if row is None:
        raise ApiError("not_found", "未找到该单据。", 404)
    return row


def _purchase_detail(number):
    order = _order(PURCHASE_COLUMNS, PURCHASE_SOURCE, "purchase_no", number)
    order["items"] = db.fetch_all(
        """SELECT d.product_code,p.product_name,d.quantity,d.unit_cost,d.remaining_quantity
           FROM purchase_order_detail d JOIN product p USING(product_code)
           WHERE d.purchase_no=%s ORDER BY d.product_code""", (number,),
    )
    order["transactions"] = db.fetch_all(
        """SELECT t.transaction_id,t.transaction_time,t.transaction_type,t.product_code,p.product_name,t.quantity_change
           FROM stock_transaction t JOIN product p USING(product_code)
           WHERE t.reference_no=%s AND t.refund_id IS NULL AND t.transaction_type<>'销售出库'
           ORDER BY t.transaction_id""", (number,),
    )
    order["operations"] = db.fetch_all(
        f"SELECT {OP_COLUMNS} FROM {OP_SOURCE} WHERE o.source_no=%s AND o.action IN "
        "('创建采购单','确认入库','取消采购','整单冲销') ORDER BY o.occurred_at,o.operation_id", (number,),
    )
    return order


def _refunds(number, operation_id=None):
    where = " AND r.request_no=%s" if operation_id is not None else ""
    params = (number, operation_id.encode("ascii")) if operation_id is not None else (number,)
    rows = db.fetch_all(
        """SELECT r.refund_id,r.sales_no,r.employee_code,COALESCE(e.employee_name,'—') AS employee_name,
                  COALESCE(CONVERT(r.request_no USING utf8mb4), CONCAT('REF-',r.refund_id)) AS request_no,
                  r.occurred_at,s.payment_method, (SELECT COALESCE(SUM(t.refund_amount),0) FROM stock_transaction t
                                  WHERE t.refund_id=r.refund_id) AS refund_amount
           FROM sales_refund r JOIN sales_order s USING(sales_no)
           LEFT JOIN employee e ON e.employee_code=r.employee_code
           WHERE r.sales_no=%s""" + where + " ORDER BY r.occurred_at DESC,r.refund_id DESC", params,
    )
    for row in rows:
        row["items"] = db.fetch_all(
            """SELECT t.product_code,p.product_name,t.quantity_change AS quantity,d.unit_price
               FROM stock_transaction t JOIN product p USING(product_code)
               JOIN sales_order_detail d ON d.sales_no=%s AND d.product_code=t.product_code
               WHERE t.refund_id=%s ORDER BY t.product_code""", (number, row.pop("refund_id")),
        )
    return rows


def _sale_detail(number):
    order = _order(SALE_COLUMNS, SALE_SOURCE, "sales_no", number)
    order["items"] = db.fetch_all(
        """SELECT d.product_code,p.product_name,d.quantity,d.refunded_quantity,d.unit_price,d.list_unit_price
           FROM sales_order_detail d JOIN product p USING(product_code)
           WHERE d.sales_no=%s ORDER BY d.product_code""", (number,),
    )
    if g.user["role"] == "manager":
        allocations = {}
        for row in db.fetch_all(
            """SELECT product_code,purchase_no,allocated_quantity AS quantity,returned_quantity,unit_cost
               FROM sales_order_detail_batch WHERE sales_no=%s ORDER BY purchase_no""", (number,),
        ):
            allocations.setdefault(row.pop("product_code"), []).append(row)
        for item in order["items"]:
            item["allocations"] = allocations.get(item["product_code"], [])
    order["refunds"] = _refunds(number)
    return order


def _items(data, amount=None):
    rows = data.get("items")
    if not isinstance(rows, list) or not 1 <= len(rows) <= 200:
        raise invalid("请提交 1 到 200 条商品明细。")
    items = {}
    for item in rows:
        if not isinstance(item, dict):
            raise invalid("商品明细格式无效。")
        code = string(item.get("product_code"), "商品编码", 40)
        quantity = integer(item.get("quantity"), "数量")
        if not quantity or code.casefold() in items:
            raise invalid("数量必须大于零，同一商品只能填写一次。")
        row = (code, quantity)
        if amount:
            row += (price(item.get(amount), "单价").quantize(Decimal("0.01")),)
        items[code.casefold()] = row
    return [items[key] for key in sorted(items)]


def _db_business_error(error):
    if error.args and error.args[0] == 1644:
        return _conflict(error.args[1])
    return None


@contextmanager
def _operation_lock(operation_id):
    key = hashlib.sha256(f"{db.get_connection().db!r}:workbench:{operation_id}".encode()).hexdigest()
    if db.fetch_one("SELECT GET_LOCK(%s,0) AS acquired", (key,))["acquired"] != 1:
        raise ApiError("operation_pending", "该操作仍在处理中，请按原编号查询。", 503)
    try:
        yield
    finally:
        if db.get_connection().open:
            db.fetch_one("SELECT RELEASE_LOCK(%s)", (key,))


def _run_procedure(operation_id, procedure, parameters, audit_trigger, target_table):
    trigger = db.fetch_one(
        """SELECT 1 FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA=DATABASE()
           AND EVENT_OBJECT_TABLE=%s AND TRIGGER_NAME=%s""", (target_table, audit_trigger),
    )
    if not trigger:
        raise ApiError("migration_required", "缺少工作台数据库迁移，请联系管理员。", 503)
    db.execute("SET @workbench_operation=%s, @workbench_auth_version=%s", (operation_id, session["auth_version"]))
    try:
        with db.get_connection().cursor() as cursor:
            cursor.callproc(procedure, parameters)
            while cursor.nextset():
                pass
    except MySQLError as error:
        business_error = _db_business_error(error)
        if business_error is None:
            raise
        with db.transaction():
            _finish(operation_id, "失败", business_error.message)
        raise business_error from None
    finally:
        if db.get_connection().open:
            db.execute("SET @workbench_operation=NULL, @workbench_auth_version=NULL")
    recorded = db.fetch_one("SELECT status FROM workbench_operation WHERE operation_id=%s", (operation_id,))
    if recorded["status"] != "成功":
        message = "该请求编号已用于其他退货记录。" if target_table == "sales_refund" else "未能确认本次操作的记录。"
        with db.transaction():
            _finish(operation_id, "失败", message)
        raise _conflict(message)


@bp.get("/purchases")
@require_roles("manager", "buyer")
def purchase_list():
    return order_list(PURCHASE_COLUMNS, PURCHASE_SOURCE, "purchase_date", ("o.purchase_no", "s.supplier_name"), PURCHASE_STATES)


@bp.get("/purchases/<number>")
@require_roles("manager", "buyer")
def get_purchase(number):
    return success(_purchase_detail(number))


def _purchase_fields(data):
    return (string(data.get("supplier_code"), "供应商编码", 20),
            string(data.get("remark"), "备注", 255, required=False), _items(data, "unit_cost"))


def _save_purchase_items(number, items):
    with db.get_connection().cursor() as cursor:
        cursor.executemany(
            "INSERT INTO purchase_order_detail(purchase_no,product_code,quantity,unit_cost) VALUES (%s,%s,%s,%s)",
            [(number, *item) for item in items],
        )


@bp.post("/purchases")
@require_roles("manager", "buyer")
def new_purchase():
    data = json_body()
    operation_id = _operation_id(data)
    supplier, remark, items = _purchase_fields(data)
    with db.transaction():
        row = _reserve(operation_id, ("创建采购单",), "创建采购单", f"PO-{uuid4().hex}", [supplier, remark, items])
        number = row["source_no"]
        if row["status"] != "成功":
            db.execute("INSERT INTO purchase_order(purchase_no,supplier_code,employee_code,remark) VALUES (%s,%s,%s,%s)",
                       (number, supplier, g.user["employee_code"], remark))
            _save_purchase_items(number, items)
            _finish(operation_id)
    return success(_purchase_detail(number))


def _lock_purchase(number):
    row = db.fetch_one("SELECT status FROM purchase_order WHERE purchase_no=%s FOR UPDATE", (number,))
    if row is None:
        raise ApiError("not_found", "未找到该采购单。", 404)
    return row["status"]


@bp.patch("/purchases/<number>")
@require_roles("manager", "buyer")
def edit_purchase(number):
    supplier, remark, items = _purchase_fields(json_body())
    with db.transaction():
        if _lock_purchase(number) != "待入库":
            raise _conflict("只有待入库采购单可以编辑。")
        db.execute("UPDATE purchase_order SET supplier_code=%s,remark=%s WHERE purchase_no=%s", (supplier, remark, number))
        db.execute("DELETE FROM purchase_order_detail WHERE purchase_no=%s", (number,))
        _save_purchase_items(number, items)
    return success(_purchase_detail(number))


@bp.post("/purchases/<number>/<any(receive,cancel):mode>")
@require_roles("manager", "buyer")
def post_purchase(number, mode):
    data = json_body()
    operation_id = _operation_id(data)
    expected = "待入库" if mode == "receive" else choice(data.get("expected_status"), "确认时的采购单状态", ("待入库", "已入库"))
    action = "确认入库" if mode == "receive" else ("取消采购" if expected == "待入库" else "整单冲销")
    if action == "整单冲销" and g.user["role"] != "manager":
        raise ApiError("forbidden", "仅店长可冲销已入库采购。", 403)
    with _operation_lock(operation_id):
        with db.transaction():
            state = _lock_purchase(number)
            row = _reserve(operation_id, (action,), action, number, [number, expected])
            pending = row["status"] != "成功"
            if pending and state != expected:
                raise _conflict("采购单状态已变化，请重新查询后再确认。")
        if pending:
            procedure = "sp_receive_purchase_order" if mode == "receive" else "sp_cancel_purchase_order"
            _run_procedure(operation_id, procedure, (number,), "trg_workbench_purchase_status", "purchase_order")
    return success(_purchase_detail(number))


@bp.get("/sales")
@require_roles("manager", "cashier")
def sale_list():
    return order_list(SALE_COLUMNS, SALE_SOURCE, "sales_date", ("o.sales_no",), SALE_STATES)


@bp.get("/sales/<number>")
@require_roles("manager", "cashier")
def get_sale(number):
    return success(_sale_detail(number))


def _post_sale(number, customer, items, method, expected_level, expected_rate, expected_total):
    member = None
    rate = 10000
    if customer:
        member = db.fetch_one(
            "SELECT customer_code,member_level,balance FROM customer WHERE customer_code=%s FOR UPDATE",
            (customer,),
        )
        if not member:
            raise _conflict("客户档案不存在，请重新查询手机号。")
        customer = member["customer_code"]
    level = member["member_level"] if member else None
    if method == "balance":
        if not member:
            raise _conflict("余额支付需先查询客户手机号。")
        rate = db.fetch_one(
            "SELECT discount_bps FROM member_level WHERE member_level=%s FOR SHARE", (level,),
        )["discount_bps"]
        if level != expected_level or rate != expected_rate:
            raise _conflict("会员等级或折扣已变化，请重新查询并核对金额。")

    db.execute(
        """INSERT INTO sales_order(sales_no,customer_code,employee_code,payment_method,member_level_snapshot,discount_bps)
           VALUES (%s,%s,%s,%s,%s,%s)""",
        (number, customer, g.user["employee_code"], method, level, rate),
    )
    sold_codes = set()
    total = Decimal("0.00")
    for code, qty, list_price in items:
        product = db.fetch_one(
            "SELECT product_code,selling_price,purchase_price,status FROM product WHERE product_code=%s FOR UPDATE", (code,),
        )
        if not product or product["status"] != "在售" or product["selling_price"] != list_price:
            raise _conflict(f"{code} 已停售、不可用或标准售价已变化，请刷新商品。")
        # MySQL's accent-insensitive collation can resolve two input codes to the same SKU.
        code = product["product_code"]
        if code in sold_codes:
            raise _conflict(f"{code} 在销售明细中重复。")
        sold_codes.add(code)
        unit_price = (list_price * rate / 10000).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
        db.execute(
            """INSERT INTO sales_order_detail(sales_no,product_code,quantity,unit_price,unit_cost,list_unit_price)
               VALUES (%s,%s,%s,%s,%s,%s)""", (number, code, qty, unit_price, product["purchase_price"], list_price),
        )
        total += qty * unit_price
    if expected_total is not None and total != expected_total:
        raise _conflict("实付金额已变化，请重新核对后提交。")
    if method == "balance" and total:
        balance = member["balance"] - total
        if balance < 0:
            raise _conflict("卡内余额不足，请充值或改用线下收款。")
        db.execute("UPDATE customer SET balance=%s WHERE customer_code=%s", (balance, customer))
        db.execute(
            """INSERT INTO member_balance_transaction(customer_code,employee_code,entry_type,amount,balance_after,sales_no)
               VALUES (%s,%s,'payment',%s,%s,%s)""",
            (customer, g.user["employee_code"], -total, balance, number),
        )


@bp.post("/sales")
@require_roles("manager", "cashier")
def new_sale():
    data = json_body()
    operation_id = _operation_id(data)
    customer = string(data.get("customer_code"), "客户编码", 20, required=False)
    items = _items(data, "unit_price")
    method = choice(data.get("payment_method", "offline"), "支付方式", ("offline", "balance"))
    level = rate = total = None
    payload = [customer, items]
    if "payment_method" in data:
        total = money_amount(data.get("expected_total"), "确认实付金额", allow_zero=True)
        if method == "balance":
            level = string(data.get("member_level"), "会员等级", 10)
            rate = integer(data.get("discount_bps"), "确认折扣")
            if not 1 <= rate <= 10000:
                raise invalid("确认折扣超出范围。")
        payload.extend((method, level, rate, total))
    failure = None
    with db.transaction():
        row = _reserve(operation_id, ("销售开单",), "销售开单", f"SO-{uuid4().hex}", payload)
        number = row["source_no"]
        if row["status"] != "成功":
            db.execute("SAVEPOINT before_sale")
            try:
                _post_sale(number, customer, items, method, level, rate, total)
            except ApiError as error:
                failure = error
            except MySQLError as error:
                failure = _db_business_error(error)
                if failure is None:
                    raise
            if failure is None:
                _finish(operation_id)
            else:
                db.execute("ROLLBACK TO SAVEPOINT before_sale")
                _finish(operation_id, "失败", failure.message)
    if failure is not None:
        raise failure
    return success(_sale_detail(number))


@bp.post("/sales/<number>/refunds")
@require_roles("manager", "cashier")
def new_refund(number):
    data = json_body()
    operation_id = _operation_id(data)
    items = _items(data)
    with _operation_lock(operation_id):
        with db.transaction():
            _order("o.sales_no", SALE_SOURCE, "sales_no", number)
            row = _reserve(operation_id, ("原单退货",), "原单退货", number, [number, items])
        if row["status"] != "成功":
            if all(re.fullmatch(r"[A-Za-z0-9_-]+", code) for code, _ in items):
                # Preserve the byte representation used by existing request numbers.
                codes = ",".join(code for code, _ in items)
                quantities = ",".join(str(qty) for _, qty in items)
            else:
                codes = json.dumps([{"product_code": code, "quantity": qty} for code, qty in items],
                                   ensure_ascii=False, separators=(",", ":"))
                quantities = None
            _run_procedure(operation_id, "sp_refund_sales_order", (number, codes, quantities, operation_id, g.user["employee_code"]),
                           "trg_workbench_refund", "sales_refund")
    return success(_refunds(number, operation_id)[0])


@bp.get("/operations")
@require_roles("manager")
def operation_list():
    return order_list(OP_COLUMNS, OP_SOURCE, "occurred_at", ("o.operation_id", "o.source_no", "e.employee_name", "o.action"),
                      ("处理中", "成功", "失败"))


@bp.get("/operations/<operation_id>")
@require_roles()
def get_operation(operation_id):
    row = db.fetch_one(f"SELECT {OP_COLUMNS} FROM {OP_SOURCE} WHERE o.operation_id=%s", (operation_id,))
    if not row or (g.user["role"] != "manager" and row["employee_code"] != g.user["employee_code"]):
        raise ApiError("not_found", "暂未查到该操作。", 404)
    if row["status"] == "成功":
        if row["action"] == "销售开单":
            sale = _order(SALE_COLUMNS, SALE_SOURCE, "sales_no", row["source_no"])
            row.update(total=sale["total"], payment_method=sale["payment_method"])
        if row["action"] == "原单退货":
            refund = _refunds(row["source_no"], row["operation_id"])[0]
            row.update(refund_amount=refund["refund_amount"], payment_method=refund["payment_method"])
        if row["action"] == "会员充值":
            row.update(recharge_receipt(operation_id))
    return success(row)
