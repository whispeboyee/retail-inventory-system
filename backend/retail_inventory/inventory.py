from datetime import timedelta

from flask import Blueprint, request

from . import db
from .api import invalid, like_search, optional_date, page_query, status_filter, string, success
from .auth import require_roles


bp = Blueprint("inventory", __name__)
ALERT_SOURCE = "v_inventory_alert a JOIN product p ON p.product_code=a.product_code"
ALERT_COLUMNS = "a.product_code, a.product_name, a.category_name, p.unit, p.status, a.stock_quantity, a.safety_stock, a.stock_status"
STOCK_STATUS = """CASE
    WHEN p.status='停售' THEN '停售'
    WHEN p.stock_quantity=0 THEN '缺货'
    WHEN p.stock_quantity<=p.safety_stock THEN '库存偏低'
    ELSE '正常' END"""
INVENTORY_SOURCE = f"""(
    SELECT p.product_code, p.product_name, c.category_name, p.unit, p.status, p.stock_quantity,
           p.safety_stock, {STOCK_STATUS} AS stock_status
    FROM product p JOIN category c ON c.category_code=p.category_code
) i"""
LEDGER_SOURCE = """(
    SELECT t.transaction_id, t.transaction_time, t.product_code, p.product_name, t.quantity_change,
           CASE WHEN r.refund_id IS NOT NULL THEN '销售退货'
                WHEN t.transaction_type='库存调整' AND t.quantity_change<0 AND d.purchase_no IS NOT NULL
                  THEN '采购冲销'
                ELSE t.transaction_type END AS transaction_type,
           CASE WHEN r.refund_id IS NOT NULL
                  THEN COALESCE(CONVERT(r.request_no USING utf8mb4), CONCAT('REF-',r.refund_id))
                ELSE t.reference_no END AS source_no,
           r.sales_no AS related_no
    FROM stock_transaction t JOIN product p USING(product_code)
    LEFT JOIN sales_refund r ON r.refund_id=t.refund_id
    LEFT JOIN purchase_order_detail d ON t.transaction_type='库存调整' AND t.refund_id IS NULL
      AND d.purchase_no=t.reference_no AND d.product_code=t.product_code
) l"""
RECONCILIATION_SOURCE = f"""(
    SELECT i.*, COALESCE(b.quantity,0) AS batch_quantity, COALESCE(t.quantity,0) AS ledger_quantity,
           i.stock_quantity-COALESCE(b.quantity,0) AS batch_difference,
           i.stock_quantity-COALESCE(t.quantity,0) AS ledger_difference
    FROM {INVENTORY_SOURCE}
    LEFT JOIN (
        SELECT d.product_code, CAST(SUM(d.remaining_quantity) AS SIGNED) AS quantity
        FROM purchase_order_detail d JOIN purchase_order o USING(purchase_no)
        WHERE o.status='已入库' GROUP BY d.product_code
    ) b ON b.product_code=i.product_code
    LEFT JOIN (
        SELECT product_code, CAST(SUM(quantity_change) AS SIGNED) AS quantity
        FROM stock_transaction GROUP BY product_code
    ) t ON t.product_code=i.product_code
) i"""


def _inventory_page(columns, source, qualifier, statuses):
    conditions = []
    params = []
    keyword = like_search()
    status = status_filter(statuses)
    if keyword:
        conditions.append(f"({qualifier}.product_code LIKE %s ESCAPE '!' OR {qualifier}.product_name LIKE %s ESCAPE '!')")
        params.extend((keyword, keyword))
    if status:
        conditions.append(f"{qualifier}.stock_status=%s")
        params.append(status)
    return success(page_query(columns, source, f"{qualifier}.product_code", conditions, params))


@bp.get("/inventory")
@require_roles("manager", "buyer")
def stock():
    return _inventory_page("i.*", INVENTORY_SOURCE, "i", ("正常", "库存偏低", "缺货", "停售"))


@bp.get("/inventory/alerts")
@require_roles("manager", "buyer")
def alerts():
    return _inventory_page(ALERT_COLUMNS, ALERT_SOURCE, "a", ("缺货", "库存偏低"))


@bp.get("/inventory/batches")
@require_roles("manager", "buyer")
def batches():
    code = string(request.args.get("product_code"), "商品编码", 40)
    return success(page_query(
        "d.purchase_no, o.received_at, d.quantity, d.remaining_quantity, d.unit_cost",
        "purchase_order_detail d JOIN purchase_order o USING(purchase_no)",
        "o.received_at, d.purchase_no",
        ["d.product_code=%s", "o.status='已入库'"], [code],
    ))


@bp.get("/inventory/ledger")
@require_roles("manager", "buyer")
def ledger():
    conditions, params = [], []
    keyword = like_search()
    if keyword:
        conditions.append("""(l.product_code LIKE %s ESCAPE '!' OR l.product_name LIKE %s ESCAPE '!'
            OR l.source_no LIKE %s ESCAPE '!' OR l.related_no LIKE %s ESCAPE '!')""")
        params.extend([keyword] * 4)
    code = string(request.args.get("product_code"), "商品编码", 40, required=False)
    if code:
        conditions.append("l.product_code=%s")
        params.append(code)
    status = status_filter(("采购入库", "采购冲销", "销售出库", "销售退货", "库存调整"))
    if status:
        conditions.append("l.transaction_type=%s")
        params.append(status)
    start = optional_date(request.args.get("start_date") or None, "开始日期")
    end = optional_date(request.args.get("end_date") or None, "结束日期")
    if start and end and start > end:
        raise invalid("开始日期不能晚于结束日期。")
    if start:
        conditions.append("l.transaction_time >= %s")
        params.append(start)
    if end:
        conditions.append("l.transaction_time <= %s")
        params.append(f"{end} 23:59:59")
    return success(page_query(
        "l.*", LEDGER_SOURCE, "l.transaction_time DESC, l.transaction_id DESC", conditions, params,
    ))


@bp.get("/inventory/reconciliation")
@require_roles("manager")
def reconciliation():
    differences = request.args.get("differences", "")
    if differences not in ("", "0", "1"):
        raise invalid("仅显示差异商品须为 0 或 1。")
    keyword = like_search()
    conditions, params = [], []
    if keyword:
        conditions.append("(i.product_code LIKE %s ESCAPE '!' OR i.product_name LIKE %s ESCAPE '!')")
        params.extend((keyword, keyword))
    if differences == "1":
        conditions.append("(i.batch_difference<>0 OR i.ledger_difference<>0)")
    result = page_query("i.*", RECONCILIATION_SOURCE, "i.product_code", conditions, params)

    # Check both original allocations and returns, even if the two discrepancies cancel out.
    sales_filter = ""
    if keyword:
        sales_filter = """WHERE d.sales_no LIKE %s ESCAPE '!' OR d.product_code LIKE %s ESCAPE '!'
            OR p.product_name LIKE %s ESCAPE '!'"""
    result["sales_differences"] = db.fetch_all(
        f"""SELECT d.sales_no, d.product_code, p.product_name, d.quantity-d.refunded_quantity AS net_quantity,
                   CAST(COALESCE(SUM(b.allocated_quantity-b.returned_quantity),0) AS SIGNED) AS allocated_quantity,
                   d.quantity-CAST(COALESCE(SUM(b.allocated_quantity),0) AS SIGNED) AS sold_difference,
                   d.refunded_quantity-CAST(COALESCE(SUM(b.returned_quantity),0) AS SIGNED) AS returned_difference
            FROM sales_order_detail d JOIN product p USING(product_code)
            LEFT JOIN sales_order_detail_batch b USING(sales_no, product_code)
            {sales_filter}
            GROUP BY d.sales_no, d.product_code, p.product_name, d.quantity, d.refunded_quantity
            HAVING sold_difference<>0 OR returned_difference<>0
            ORDER BY d.sales_no DESC, d.product_code""",
        [keyword] * 3 if keyword else (),
    )
    return success(result)


@bp.get("/overview")
@require_roles("manager")
def overview():
    today = db.fetch_one("SELECT CURRENT_DATE() AS store_date")["store_date"]
    tomorrow = today + timedelta(days=1)
    sales = db.fetch_one(
        """SELECT COUNT(DISTINCT s.sales_no) AS sales_count,
                  COALESCE(SUM(d.quantity*d.unit_price),0) AS sales_amount
           FROM sales_order s JOIN sales_order_detail d ON d.sales_no=s.sales_no
           WHERE s.sales_date >= %s AND s.sales_date < %s""",
        (today, tomorrow),
    )
    refunds = db.fetch_one(
        """SELECT COALESCE(SUM(refund_amount),0) AS refund_amount
           FROM stock_transaction
           WHERE refund_id IS NOT NULL AND transaction_time >= %s AND transaction_time < %s""",
        (today, tomorrow),
    )
    purchase_count = db.fetch_one("SELECT COUNT(*) AS total FROM purchase_order WHERE status='待入库'")["total"]
    alert_count = db.fetch_one("SELECT COUNT(*) AS total FROM v_inventory_alert")["total"]
    recent_sales = db.fetch_all(
        """SELECT s.sales_no, s.sales_date, s.customer_code, COALESCE(c.customer_name,'散客') AS customer_name,
                  s.employee_code, e.employee_name, s.status,
                  (SELECT COALESCE(SUM(d.quantity*d.unit_price),0)
                   FROM sales_order_detail d WHERE d.sales_no=s.sales_no) AS total
           FROM sales_order s JOIN employee e ON e.employee_code=s.employee_code
           LEFT JOIN customer c ON c.customer_code=s.customer_code
           ORDER BY s.sales_date DESC, s.sales_no DESC LIMIT 5"""
    )
    recent_purchases = db.fetch_all(
        """SELECT p.purchase_no, p.supplier_code, s.supplier_name, p.employee_code, e.employee_name,
                  p.purchase_date, p.received_at, p.status, p.remark,
                  (SELECT COALESCE(SUM(d.quantity*d.unit_cost),0)
                   FROM purchase_order_detail d WHERE d.purchase_no=p.purchase_no) AS total
           FROM purchase_order p JOIN supplier s ON s.supplier_code=p.supplier_code
           JOIN employee e ON e.employee_code=p.employee_code
           ORDER BY p.purchase_date DESC, p.purchase_no DESC LIMIT 5"""
    )
    recent_alerts = db.fetch_all(f"SELECT {ALERT_COLUMNS} FROM {ALERT_SOURCE} ORDER BY a.stock_quantity, a.product_code LIMIT 5")
    return success({
        "net_sales": sales["sales_amount"] - refunds["refund_amount"],
        "sales_count": sales["sales_count"],
        "purchase_count": purchase_count,
        "alert_count": alert_count,
        "purchases": recent_purchases,
        "sales": recent_sales,
        "alerts": recent_alerts,
    })
