from dataclasses import dataclass
from functools import partial

from flask import Blueprint, g, request

from . import db
from .api import (
    ApiError, boolean, choice, integer, invalid, json_body, like_search, optional_date,
    page_query, price, status_filter, string, success,
)
from .auth import ROLES, require_roles
from .members import MEMBER_LEVELS, phone_number


bp = Blueprint("records", __name__)
PRODUCT_STATUSES = ("在售", "停售")
STAFF_JOB_TITLES = ("采购员", "收银员")
RESOURCE_PATH = "/<any(products,categories,suppliers,customers,employees):resource>"


@dataclass(frozen=True)
class Record:
    table: str
    roles: tuple
    code_size: int
    fields: dict
    required: tuple = ()

    @property
    def code(self):
        return f"{self.table}_code"

    @property
    def name(self):
        return f"{self.table}_name"


def text_field(label, limit, *, required=False):
    return partial(string, label=label, limit=limit, required=required)


def staff_job_title(value):
    if value not in STAFF_JOB_TITLES:
        raise invalid("岗位名称请选择采购员或收银员。")
    return value


RECORDS = {
    "products": Record("product", ROLES, 40, {
        "product_name": text_field("商品名称", 120, required=True),
        "category_code": text_field("分类编码", 20, required=True),
        "supplier_code": text_field("供应商编码", 20),
        "unit": text_field("单位", 20, required=True),
        "selling_price": partial(price, label="标准售价"),
        "safety_stock": partial(integer, label="安全库存"),
        "status": partial(choice, label="商品状态", options=PRODUCT_STATUSES),
    }, required=("category_code",)),
    "categories": Record("category", ROLES, 20, {
        "category_name": text_field("分类名称", 60, required=True),
        "description": text_field("说明", 255),
    }),
    "suppliers": Record("supplier", ("manager", "buyer"), 20, {
        "supplier_name": text_field("供应商名称", 120, required=True),
        "contact_name": text_field("联系人", 60),
        "phone": text_field("联系电话", 30),
        "address": text_field("地址", 255),
    }),
    "customers": Record("customer", ("manager", "cashier"), 20, {
        "customer_name": text_field("客户名称", 100, required=True),
        "phone": phone_number,
        "member_level": partial(choice, label="档案等级", options=MEMBER_LEVELS),
    }),
    "employees": Record("employee", ("manager",), 20, {
        "employee_name": text_field("员工姓名", 60, required=True),
        "job_title": staff_job_title,
        "phone": text_field("联系电话", 30),
        "hire_date": partial(optional_date, label="入职日期"),
        "is_active": partial(boolean, label="在职状态"),
    }),
}


def _read_sql(record):
    names = [record.code, *record.fields]
    if record.table == "customer" and g.user["role"] != "manager":
        names.remove("phone")
    fields = [f"r.{name}" for name in names]
    source = f"{record.table} r"
    if record.table == "customer":
        fields.append("r.balance")
    if record.table == "product":
        source += " JOIN category c ON c.category_code=r.category_code LEFT JOIN supplier s ON s.supplier_code=r.supplier_code"
        fields.extend(("c.category_name", "s.supplier_name", "r.stock_quantity"))
        if g.user["role"] in ("manager", "buyer"):
            fields.append("r.purchase_price")
    return ", ".join(fields), source


def _output(row):
    if "is_active" in row:
        row["is_active"] = bool(row["is_active"])
    return row


@bp.get(RESOURCE_PATH)
@require_roles()
def record_list(resource):
    record = RECORDS[resource]
    if g.user["role"] not in record.roles:
        raise ApiError("forbidden", "当前岗位无权查看该档案。", 403)
    keyword = like_search()
    conditions = []
    params = []
    if keyword:
        conditions.append(f"(r.{record.code} LIKE %s ESCAPE '!' OR r.{record.name} LIKE %s ESCAPE '!')")
        params.extend((keyword, keyword))
    if resource == "products":
        status = status_filter(PRODUCT_STATUSES)
        if status:
            conditions.append("r.status=%s")
            params.append(status)
    columns, source = _read_sql(record)
    result = page_query(columns, source, f"r.{record.code}", conditions, params)
    result["items"] = [_output(row) for row in result["items"]]
    return success(result)


def _validated_values(record, data, *, create):
    allowed = set(record.fields)
    if create:
        allowed.add(record.code)
    if set(data) - allowed:
        raise invalid("请求包含未知或只读字段。")
    required = (record.code, record.name, *record.required)
    if not data or (create and any(key not in data for key in required)):
        raise invalid("请填写编码、名称和必填字段。")
    values = {key: record.fields[key](value) for key, value in data.items() if key != record.code}
    if create:
        values[record.code] = string(data[record.code], "编码", record.code_size)
    return values


def _read_one(record, code):
    columns, source = _read_sql(record)
    return _output(db.fetch_one(f"SELECT {columns} FROM {source} WHERE r.{record.code}=%s", (code,)))


@bp.post(RESOURCE_PATH)
@require_roles()
def create_record(resource):
    role = g.user["role"]
    if role != "manager" and not (role == "cashier" and resource == "customers"):
        raise ApiError("forbidden", "当前岗位无权新增该档案。", 403)
    record = RECORDS[resource]
    data = json_body()
    if resource == "employees" and "job_title" not in data:
        raise invalid("岗位名称请选择采购员或收银员。")
    values = _validated_values(record, data, create=True)
    columns = ", ".join(values)
    placeholders = ", ".join(["%s"] * len(values))
    with db.transaction():
        db.execute(f"INSERT INTO {record.table} ({columns}) VALUES ({placeholders})", tuple(values.values()))
        row = _read_one(record, values[record.code])
    return success(row, 201)


@bp.patch(RESOURCE_PATH + "/<path:code>")
@require_roles("manager")
def update_record(resource, code):
    record = RECORDS[resource]
    code = string(code, "编码", record.code_size)
    values = _validated_values(record, json_body(), create=False)
    assignments = ", ".join(f"{key}=%s" for key in values)
    with db.transaction():
        columns = record.code
        if resource == "employees":
            columns += ", is_active"
        previous = db.fetch_one(f"SELECT {columns} FROM {record.table} WHERE {record.code}=%s FOR UPDATE", (code,))
        if previous is None:
            raise ApiError("not_found", "未找到指定档案。", 404)
        if resource == "employees" and ("job_title" in values or values.get("is_active") is False):
            account = db.fetch_one("SELECT role FROM employee_account WHERE employee_code=%s FOR UPDATE", (code,))
            if account and account["role"] == "manager":
                if "job_title" in values:
                    raise ApiError("manager_protected", "店长的岗位名称固定为店长。", 409)
                raise ApiError("manager_protected", "店长的员工档案必须保持在职。", 409)
        db.execute(f"UPDATE {record.table} SET {assignments} WHERE {record.code}=%s", (*values.values(), code))
        if resource == "employees" and "is_active" in values and bool(previous["is_active"]) != values["is_active"]:
            db.execute("UPDATE employee_account SET auth_version=auth_version+1 WHERE employee_code=%s", (code,))
        row = _read_one(record, code)
    return success(row)
