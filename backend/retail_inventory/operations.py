import hashlib
import json
import re

from flask import g

from . import db
from .api import ApiError, invalid


def _operation_id(data):
    value = data.get("operation_id")
    if not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", value):
        raise invalid("操作编号须为 1 到 64 位英文字母、数字、下划线或连字符。")
    return value


def _conflict(message):
    return ApiError("conflict", message, 409)


def _reserve(operation_id, actions, action, number, payload):
    digest = hashlib.sha256(json.dumps(payload, ensure_ascii=True, default=str).encode()).hexdigest()
    db.execute(
        """INSERT INTO workbench_operation(operation_id,employee_code,action,source_no,request_hash)
           VALUES (%s,%s,%s,%s,%s) ON DUPLICATE KEY UPDATE operation_id=workbench_operation.operation_id""",
        (operation_id, g.user["employee_code"], action, number, digest),
    )
    row = db.fetch_one(
        "SELECT employee_code,action,source_no,request_hash,status,message FROM workbench_operation WHERE operation_id=%s FOR UPDATE",
        (operation_id,),
    )
    if row["employee_code"] != g.user["employee_code"] or row["action"] not in actions or row["request_hash"] != digest:
        raise _conflict("该操作编号已用于其他请求。")
    if row["status"] == "失败":
        raise _conflict(row["message"])
    return row


def _finish(operation_id, status="成功", message=None):
    db.execute(
        "UPDATE workbench_operation SET status=%s,message=%s,occurred_at=CURRENT_TIMESTAMP WHERE operation_id=%s AND status='处理中'",
        (status, message, operation_id),
    )
