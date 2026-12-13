import re
import secrets
from functools import wraps

import click
from flask import Blueprint, g, redirect, request, session
from flask.cli import with_appcontext
from pymysql import MySQLError
from werkzeug.security import check_password_hash, generate_password_hash

from . import db
from .api import ApiError, boolean, choice, invalid, json_body, like_search, page_query, string, success


bp = Blueprint("auth", __name__)
ROLES = ("manager", "buyer", "cashier")
ACCOUNT_SOURCE = "employee e LEFT JOIN employee_account a ON a.employee_code=e.employee_code"
ACCOUNT_COLUMNS = "e.employee_code, e.employee_name, e.is_active, a.username, a.role, a.is_enabled"
DUMMY_HASH = generate_password_hash(secrets.token_hex(32))


def _user(row):
    return {key: row[key] for key in ("employee_code", "employee_name", "role")}


def _account_summary(row):
    row["is_active"] = bool(row["is_active"])
    if row["is_enabled"] is not None:
        row["is_enabled"] = bool(row["is_enabled"])
    return row


def _csrf_token():
    if "csrf_token" not in session:
        session["csrf_token"] = secrets.token_urlsafe(32)
    return session["csrf_token"]


def _require_csrf():
    expected = session.get("csrf_token")
    received = request.headers.get("X-CSRF-Token", "")
    if not expected or not secrets.compare_digest(expected.encode(), received.encode()):
        raise ApiError("csrf_invalid", "请求验证已失效，请刷新页面后重试。", 403)


def _session_user(*, lock=False):
    code = session.get("employee_code")
    if code is None:
        return None
    sql = f"SELECT {ACCOUNT_COLUMNS}, a.auth_version FROM {ACCOUNT_SOURCE} WHERE e.employee_code=%s"
    row = db.fetch_one(sql + (" FOR UPDATE" if lock else ""), (code,))
    if not row or not row["is_active"] or not row["is_enabled"] or row["auth_version"] != session.get("auth_version"):
        session.clear()
        return None
    return _user(row)


def require_roles(*roles):
    def decorate(view):
        @wraps(view)
        def protected(*args, **kwargs):
            writing = request.method not in ("GET", "HEAD", "OPTIONS")
            g.user = _session_user(lock=writing)
            if g.user is None:
                raise ApiError("unauthorized", "登录已失效，请重新登录。", 401)
            if roles and g.user["role"] not in roles:
                raise ApiError("forbidden", "当前岗位无权执行此操作。", 403)
            if writing:
                _require_csrf()
            return view(*args, **kwargs)

        return protected

    return decorate


def _username(value):
    value = string(value, "登录名", 64)
    if not re.fullmatch(r"[A-Za-z0-9._-]{1,64}", value):
        raise invalid("登录名限 1 到 64 位英文字母、数字、点、下划线或连字符。")
    return value.lower()


def _password(value):
    if not isinstance(value, str) or not 8 <= len(value) <= 256 or not value.strip():
        raise invalid("密码须为 8 到 256 个字符。")
    try:
        value.encode()
    except UnicodeError:
        raise invalid("密码包含无效字符。") from None
    return value


@bp.get("/auth/session")
def session_state():
    return success({"user": _session_user(), "csrf_token": _csrf_token()})


@bp.post("/auth/login")
def login():
    _require_csrf()
    data = json_body()
    password = data.get("password")
    failure = ApiError("login_failed", "登录名或密码不正确，或账号不可用。", 401)
    try:
        username = _username(data.get("username"))
        if not isinstance(password, str) or not 1 <= len(password) <= 256:
            raise failure
        password.encode()
    except (ApiError, UnicodeError):
        raise failure from None
    row = db.fetch_one(
        f"SELECT {ACCOUNT_COLUMNS}, a.auth_version, a.password_hash FROM {ACCOUNT_SOURCE} WHERE a.username=%s",
        (username,),
    )
    try:
        matches = check_password_hash(row["password_hash"] if row else DUMMY_HASH, password)
    except ValueError:
        matches = False
    if not matches or not row or not row["is_active"] or not row["is_enabled"]:
        raise failure
    session.clear()
    session.permanent = True
    session.update(employee_code=row["employee_code"], auth_version=row["auth_version"])
    return success({"user": _user(row), "csrf_token": _csrf_token()})


@bp.post("/auth/logout")
def logout():
    _require_csrf()
    session.clear()
    return success({"user": None, "csrf_token": _csrf_token()})


@bp.get("/auth/launcher")
def launcher_logout():
    # Windows opens this URL as a top-level browser navigation without a referring site.
    if request.method != "GET" or (
        request.headers.get("Sec-Fetch-Site") != "none"
        or request.headers.get("Sec-Fetch-Mode") != "navigate"
        or request.headers.get("Sec-Fetch-Dest") != "document"
    ):
        raise ApiError("forbidden", "请通过本机启动脚本打开工作台。", 403)
    session.clear()
    return redirect("/#/login", code=303)


@bp.get("/accounts")
@require_roles("manager")
def accounts():
    keyword = like_search()
    conditions = []
    params = []
    if keyword:
        conditions.append("(e.employee_code LIKE %s ESCAPE '!' OR e.employee_name LIKE %s ESCAPE '!' OR a.username LIKE %s ESCAPE '!')")
        params.extend((keyword, keyword, keyword))
    result = page_query(ACCOUNT_COLUMNS, ACCOUNT_SOURCE, "e.employee_code", conditions, params)
    result["items"] = [_account_summary(row) for row in result["items"]]
    return success(result)


@bp.put("/accounts/<path:employee_code>")
@require_roles("manager")
def save_account(employee_code):
    code = string(employee_code, "工号", 20)
    data = json_body()
    username = _username(data.get("username"))
    role = choice(data.get("role"), "应用岗位", ROLES)
    enabled = boolean(data.get("is_enabled"), "账号状态")
    if role == "manager":
        raise ApiError("manager_protected", "店长账号由数据库初始化脚本建立，员工账号只能分配采购员或收银员。", 409)
    password_hash = generate_password_hash(_password(data["password"])) if "password" in data else None

    with db.transaction():
        current = db.fetch_one(f"SELECT {ACCOUNT_COLUMNS} FROM {ACCOUNT_SOURCE} WHERE e.employee_code=%s FOR UPDATE", (code,))
        if not current:
            raise ApiError("not_found", "未找到员工档案。", 404)
        if current["role"] == "manager":
            raise ApiError("manager_protected", "店长账号受保护，不能在员工账号中停用或修改。", 409)
        if not current["is_active"] and (enabled or current["username"] is None):
            raise invalid("仅在职员工可以开户或启用账号。")
        if current["username"] is None:
            if password_hash is None:
                raise invalid("创建账号时必须设置密码。")
            _insert_account(code, username, password_hash, role, enabled)
        else:
            changed = (username, role, enabled) != (current["username"], current["role"], bool(current["is_enabled"]))
            db.execute(
                """UPDATE employee_account
                   SET username=%s, role=%s, is_enabled=%s, password_hash=COALESCE(%s, password_hash),
                       auth_version=auth_version+%s
                   WHERE employee_code=%s""",
                (username, role, enabled, password_hash, int(changed or password_hash is not None), code),
            )
        row = db.fetch_one(f"SELECT {ACCOUNT_COLUMNS} FROM {ACCOUNT_SOURCE} WHERE e.employee_code=%s", (code,))
    return success(_account_summary(row))


def _insert_account(code, username, password_hash, role, enabled):
    db.execute(
        "INSERT INTO employee_account (employee_code, username, password_hash, role, is_enabled) VALUES (%s,%s,%s,%s,%s)",
        (code, username, password_hash, role, enabled),
    )


@click.command("reset-manager-password")
@click.option("--username", prompt="店长登录名")
@with_appcontext
def reset_manager_password(username):
    """为已有的在职店长账号重置登录密码。"""
    try:
        username = _username(username)
        password = click.prompt("新应用登录密码", hide_input=True, confirmation_prompt=True)
        password_hash = generate_password_hash(_password(password))
        with db.transaction():
            updated = db.execute(
                """UPDATE employee_account a
                   JOIN employee e ON e.employee_code=a.employee_code
                   SET a.password_hash=%s, a.auth_version=a.auth_version+1
                   WHERE a.username=%s AND a.role='manager' AND a.is_enabled=1 AND e.is_active=1""",
                (password_hash, username),
            )
            if updated != 1:
                raise click.ClickException("未找到该登录名对应的已启用在职店长账号。")
    except ApiError as error:
        raise click.ClickException(error.message) from None
    except MySQLError as error:
        number = error.args[0] if error.args else None
        raise click.ClickException(f"无法重置店长密码，请检查数据库配置（MySQL 错误号 {number}）。") from None
    click.echo(f"已重置 {username} 的密码。旧会话已失效，请使用新密码登录。")
