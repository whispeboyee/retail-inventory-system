from calendar import monthrange
from datetime import date, timedelta
from decimal import Decimal

from flask import Blueprint, request

from . import db
from .api import choice, invalid, optional_date, page_query, success
from .auth import require_roles


bp = Blueprint("reports", __name__)

PERIOD_COLUMNS = """e.event_time, e.event_id, e.sales_no, e.product_code, p.product_name,
    e.event_type, e.quantity_change, e.sales_amount, e.gross_profit"""
PERIOD_SOURCE = "v_sales_period_event e JOIN product p ON p.product_code=e.product_code"
ORDER_COLUMNS = """e.sales_date AS event_time, CONCAT('order:',JSON_ARRAY(e.sales_no,e.product_code)) AS event_id,
    e.sales_no, e.product_code, e.product_name, '原单净额' AS event_type,
    e.net_quantity AS quantity_change, e.sales_amount, e.gross_profit"""
TREND_RANGES = {"7d": (0, "day"), "1m": (1, "day"), "3m": (3, "week"), "6m": (6, "month"), "1y": (12, "month")}


def _trend_start(end, months):
    if not months:
        return end - timedelta(days=6)
    year, month = divmod(end.year * 12 + end.month - 1 - months, 12)
    month += 1
    return date(year, month, min(end.day, monthrange(year, month)[1])) + timedelta(days=1)


def _trend_bucket_end(day, granularity):
    if granularity == "month":
        return day.replace(day=monthrange(day.year, day.month)[1])
    if granularity == "week":
        return day + timedelta(days=6 - day.weekday())
    return day


@bp.get("/reports/trend")
@require_roles("manager")
def sales_trend():
    selected = choice(request.args.get("range", "7d"), "趋势区间", TREND_RANGES)
    months, granularity = TREND_RANGES[selected]
    # The connection is set to the store time zone, as are the event timestamps.
    end = db.fetch_one("SELECT CURRENT_DATE AS store_date")["store_date"]
    start = _trend_start(end, months)
    rows = db.fetch_all(
        """SELECT DATE(event_time) AS event_date, SUM(sales_amount) AS total_sales,
                  SUM(gross_profit) AS gross_profit, COUNT(*) AS event_count,
                  COUNT(*) - COUNT(gross_profit) AS anomaly_count
           FROM v_sales_period_event WHERE event_time >= %s AND event_time < %s
           GROUP BY DATE(event_time)""",
        (start, end + timedelta(days=1)),
    )
    daily = {row["event_date"]: row for row in rows}
    totals = {"total_sales": Decimal(0), "gross_profit": Decimal(0), "event_count": 0, "anomaly_count": 0}
    buckets = []
    first = start
    one_day = timedelta(days=1)
    while first <= end:
        last = min(_trend_bucket_end(first, granularity), end)
        bucket = {**dict.fromkeys(totals, 0), "start_date": first, "end_date": last}
        for offset in range((last - first).days + 1):
            row = daily.get(first + timedelta(days=offset))
            if row:
                for key in totals:
                    bucket[key] += row[key] or 0
        for key in totals:
            totals[key] += bucket[key]
        bucket["total_sales"] = Decimal(bucket["total_sales"])
        bucket["gross_profit"] = None if bucket["anomaly_count"] else Decimal(bucket["gross_profit"])
        buckets.append(bucket)
        first = last + one_day

    if totals["anomaly_count"]:
        totals["gross_profit"] = None
    return success({"range": selected, "start_date": start, "end_date": end, "granularity": granularity,
                    **totals, "buckets": buckets})


@bp.get("/reports")
@require_roles("manager")
def sales_report():
    basis = choice(request.args.get("basis", "period"), "统计口径", ("period", "order"))
    start = optional_date(request.args.get("start_date"), "开始日期")
    end = optional_date(request.args.get("end_date"), "结束日期")
    if start is None or end is None or start > end:
        raise invalid("请选择有效的开始和结束日期，开始日期不能晚于结束日期。")

    if basis == "period":
        columns, source, time_column = PERIOD_COLUMNS, PERIOD_SOURCE, "e.event_time"
        procedure = "sp_sales_period_summary"
    else:
        columns, source, time_column = ORDER_COLUMNS, "v_sales_detail e", "e.sales_date"
        procedure = "sp_sales_summary"

    conditions = [f"{time_column} >= %s"]
    params = [start]
    if end < date.max:
        conditions.append(f"{time_column} < %s")
        params.append(end + timedelta(days=1))

    result = page_query(
        columns, source, "event_time DESC, e.sales_no DESC, e.product_code, event_id", conditions, params
    )
    anomalies = db.fetch_one(
        f"SELECT COUNT(*) AS total FROM {source} WHERE {' AND '.join(conditions)} AND e.gross_profit IS NULL",
        params,
    )["total"]
    # The SQL summaries return the known profit subtotal when some detail costs are NULL.
    with db.get_connection().cursor() as cursor:
        cursor.execute(f"CALL {procedure}(%s, %s)", (start, end))
        result.update(cursor.fetchone())
    result["anomaly_count"] = anomalies
    if anomalies:
        result["gross_profit"] = None
    return success(result)
