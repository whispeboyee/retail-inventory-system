from uuid import uuid4

from flask import Blueprint, g, session

from . import db
from .api import ApiError, success


bp = Blueprint("preview", __name__)
SEED_SCHEMA = "retailpreviewseed"
# Parents first for copying. Deleting in reverse keeps foreign keys enabled.
TABLES = (
    "category", "supplier", "member_level", "customer", "employee", "employee_account",
    "product", "purchase_order", "purchase_order_detail", "sales_order",
    "sales_order_detail", "sales_order_detail_batch", "workbench_operation", "sales_refund",
    "stock_transaction", "member_balance_transaction",
)


def begin_request():
    # The lock lives on this request's MySQL connection and is released on close.
    if db.fetch_one("SELECT GET_LOCK('retailpreview:workbench', 5) AS acquired")["acquired"] != 1:
        raise ApiError("preview_busy", "测试系统正在恢复初始数据，请重试。", 503)
    state = db.fetch_one("SELECT generation FROM preview_state WHERE singleton=1")
    if not state:
        raise ApiError("preview_unavailable", "测试系统缺少初始状态，请检查测试库配置。", 503)
    g.preview_generation = state["generation"]
    if session.get("preview_generation") != g.preview_generation:
        session.clear()


def stamp_session(response):
    if session and "preview_generation" in g and session.get("preview_generation") != g.preview_generation:
        session["preview_generation"] = g.preview_generation
    return response


def reset_data():
    generation = uuid4().hex
    with db.transaction():
        db.execute("SET @retail_preview_restoring = 1")
        try:
            for table in reversed(TABLES):
                db.execute(f"DELETE FROM `{table}`")
            for table in TABLES:
                db.execute(f"INSERT INTO `{table}` SELECT * FROM `{SEED_SCHEMA}`.`{table}`")
            db.execute("UPDATE preview_state SET generation=%s WHERE singleton=1", (generation,))
        finally:
            db.execute("SET @retail_preview_restoring = 0")
    g.preview_generation = generation
    session.clear()


@bp.post("/preview/reset")
def reset_preview():
    from .auth import _csrf_token, _require_csrf

    _require_csrf()
    reset_data()
    return success({"user": None, "csrf_token": _csrf_token()})
