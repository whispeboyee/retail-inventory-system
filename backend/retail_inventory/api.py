import re
from datetime import date
from decimal import Decimal

from flask import request

from . import db


class ApiError(Exception):
    def __init__(self, code, message, status):
        super().__init__(message)
        self.code = code
        self.message = message
        self.status = status


def invalid(message):
    return ApiError("validation_error", message, 422)


def success(data, status=200):
    return {"data": data}, status


def json_body():
    data = request.get_json(silent=True)
    if not isinstance(data, dict):
        raise invalid("请提交 JSON 对象。")
    return data


def string(value, label, limit, *, required=True):
    if value is None and not required:
        return None
    if not isinstance(value, str):
        raise invalid(f"{label}必须是文本。")
    cleaned = value.strip()
    if not cleaned and not required:
        return None
    if not cleaned or len(cleaned) > limit or any(0xD800 <= ord(char) <= 0xDFFF for char in cleaned):
        raise invalid(f"{label}须为 1 到 {limit} 个字符。")
    return cleaned


def choice(value, label, options):
    if value not in options:
        raise invalid(f"{label}取值无效。")
    return value


def boolean(value, label):
    if not isinstance(value, bool):
        raise invalid(f"{label}须为布尔值。")
    return value


def integer(value, label):
    if type(value) is not int or not 0 <= value <= 2147483647:
        raise invalid(f"{label}须为 0 到 2147483647 的整数。")
    return value


def price(value, label):
    if not isinstance(value, (str, int, float)) or not re.fullmatch(r"[0-9]{1,8}(?:\.[0-9]{1,2})?", str(value)):
        raise invalid(f"{label}须为非负金额，最多 8 位整数及 2 位小数。")
    return Decimal(str(value))


def optional_date(value, label):
    if value is None:
        return None
    if isinstance(value, str) and re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", value):
        try:
            result = date.fromisoformat(value)
            if result.year >= 1000:
                return result
        except ValueError:
            pass
    raise invalid(f"{label}须为有效的 YYYY-MM-DD 日期。")


def like_search():
    value = string(request.args.get("search", ""), "搜索词", 120, required=False)
    if value is None:
        return None
    escaped = value.replace("!", "!!").replace("%", "!%").replace("_", "!_")
    return f"%{escaped}%"


def status_filter(options):
    value = request.args.get("status")
    return choice(value, "状态", options) if value else None


def page_query(columns, source, order_by, conditions, params):
    page = _page_number("page", 1, 2147483647)
    size = _page_number("size", 10, 100)
    where = " WHERE " + " AND ".join(conditions) if conditions else ""
    total = db.fetch_one(f"SELECT COUNT(*) AS total FROM {source}{where}", params)["total"]
    items = db.fetch_all(
        f"SELECT {columns} FROM {source}{where} ORDER BY {order_by} LIMIT %s OFFSET %s",
        (*params, size, (page - 1) * size),
    )
    return {"items": items, "total": total}


def _page_number(key, default, maximum):
    value = request.args.get(key, str(default))
    if not re.fullmatch(r"[0-9]{1,10}", value) or not 1 <= int(value) <= maximum:
        raise invalid(f"{key} 须为 1 到 {maximum} 的整数。")
    return int(value)
