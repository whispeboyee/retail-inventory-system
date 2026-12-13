import re
from decimal import Decimal

from flask import Blueprint, g

from . import db
from .api import ApiError, integer, invalid, json_body, string, success
from .auth import require_roles
from .operations import _finish, _operation_id, _reserve


bp = Blueprint("members", __name__)
MEMBER_LEVELS = ("普通", "银卡", "金卡")


def phone_number(value, *, required=False):
    raw = string(value, "手机号", 30, required=required)
    if raw is None:
        return None
    phone = re.sub(r"[\s()-]", "", raw)
    if re.fullmatch(r"\+861[0-9]{10}", phone):
        phone = phone[3:]
    elif re.fullmatch(r"00861[0-9]{10}", phone):
        phone = phone[4:]
    if not re.fullmatch(r"\+?[0-9]{7,15}", phone):
        raise invalid("请填写有效的手机号。")
    return phone


def money_amount(value, label, *, allow_zero=False):
    if not isinstance(value, (str, int, float)) or not re.fullmatch(r"[0-9]{1,22}(?:\.[0-9]{1,2})?", str(value)):
        raise invalid(f"{label}须为最多 22 位整数及 2 位小数的金额。")
    amount = Decimal(str(value)).quantize(Decimal("0.01"))
    if not amount and not allow_zero:
        raise invalid(f"{label}须大于零。")
    return amount


def recharge_receipt(operation_id):
    return db.fetch_one(
        """SELECT operation_id,customer_code,amount,balance_after,occurred_at FROM member_balance_transaction
           WHERE operation_id=%s AND entry_type='recharge'""", (operation_id,),
    )


@bp.post("/customers/lookup")
@require_roles("manager", "cashier")
def lookup():
    phone = phone_number(json_body().get("phone"), required=True)
    row = db.fetch_one(
        """SELECT c.customer_code,c.customer_name,c.member_level,c.balance,l.discount_bps
           FROM customer c JOIN member_level l USING(member_level) WHERE c.phone=%s""", (phone,),
    )
    if row is None:
        raise ApiError("not_found", "未找到该手机号。请核对号码或在客户档案中登记。", 404)
    return success(row)


@bp.get("/member-levels")
@require_roles("manager", "cashier")
def levels():
    return success(db.fetch_all(
        "SELECT member_level,discount_bps FROM member_level ORDER BY FIELD(member_level,'普通','银卡','金卡')",
    ))


@bp.patch("/member-levels/<level>")
@require_roles("manager")
def save_level(level):
    if level not in MEMBER_LEVELS:
        raise ApiError("not_found", "未找到会员等级。", 404)
    data = json_body()
    if set(data) != {"discount_bps"}:
        raise invalid("请提交该等级的折扣。")
    rate = integer(data["discount_bps"], "折扣")
    if not 1 <= rate <= 10000:
        raise invalid("折扣须在 0.001 折到 10 折之间。")
    with db.transaction():
        db.execute("UPDATE member_level SET discount_bps=%s WHERE member_level=%s", (rate, level))
        saved = db.fetch_one("SELECT member_level,discount_bps FROM member_level WHERE member_level=%s", (level,))
    if saved is None:
        raise ApiError("not_found", "未找到会员等级。", 404)
    return success(saved)


@bp.post("/customers/<path:code>/recharges")
@require_roles("manager", "cashier")
def recharge(code):
    code = string(code, "客户编码", 20)
    data = json_body()
    operation_id = _operation_id(data)
    amount = money_amount(data.get("amount"), "充值金额")
    with db.transaction():
        row = _reserve(operation_id, ("会员充值",), "会员充值", code, [code, amount])
        if row["status"] != "成功":
            customer = db.fetch_one(
                "SELECT customer_code,balance FROM customer WHERE customer_code=%s FOR UPDATE", (code,),
            )
            if customer is None:
                raise ApiError("not_found", "未找到客户档案。", 404)
            balance = customer["balance"] + amount
            if balance >= Decimal("1e22"):
                raise invalid("充值后余额超出系统可记账范围。")
            code = customer["customer_code"]
            db.execute("UPDATE customer SET balance=%s WHERE customer_code=%s", (balance, code))
            db.execute(
                """INSERT INTO member_balance_transaction(customer_code,employee_code,entry_type,amount,balance_after,operation_id)
                   VALUES (%s,%s,'recharge',%s,%s,%s)""",
                (code, g.user["employee_code"], amount, balance, operation_id),
            )
            _finish(operation_id)
        receipt = recharge_receipt(operation_id)
    return success(receipt)
