import os
from datetime import date, datetime, timedelta
from decimal import Decimal
from pathlib import Path
from zoneinfo import ZoneInfo

from dotenv import dotenv_values
from flask import Flask, request
from flask.json.provider import DefaultJSONProvider
from pymysql import MySQLError
from werkzeug.exceptions import HTTPException

from . import auth, db, inventory, members, orders, preview as preview_reset, records, reports
from .api import ApiError


STORE_TIME_ZONE = ZoneInfo("Asia/Shanghai")

DATABASE_ENV = {
    "DB_HOST": "MYSQL_HOST",
    "DB_PORT": "MYSQL_PORT",
    "DB_USER": "MYSQL_USER",
    "DB_PASSWORD": "MYSQL_PASSWORD",
    "DB_NAME": "MYSQL_DATABASE",
}


def load_config_values(preview):
    backend = Path(__file__).resolve().parents[1]
    if preview:
        sources = (dotenv_values(backend / ".env.preview", interpolate=False),)
    else:
        sources = (
            dotenv_values(backend / ".env", interpolate=False),
            dotenv_values(backend.parent / ".env", interpolate=False),
            os.environ,
        )
    values = {}
    for source in sources:
        values.update(source)
        for key, variable in DATABASE_ENV.items():
            if variable in source:
                values[key] = source[variable]
    return values


class RetailJSONProvider(DefaultJSONProvider):
    @staticmethod
    def default(value):
        if isinstance(value, datetime):
            time = value.astimezone(STORE_TIME_ZONE) if value.tzinfo else value.replace(tzinfo=STORE_TIME_ZONE)
            return time.isoformat(timespec="seconds")
        if isinstance(value, date):
            return value.isoformat()
        if isinstance(value, Decimal):
            return format(value, ".2f")
        return DefaultJSONProvider.default(value)


def create_app(test_config=None, *, profile="formal"):
    app = Flask(__name__)
    app.json = RetailJSONProvider(app)
    app.json.ensure_ascii = False
    if profile not in ("formal", "preview"):
        raise RuntimeError("未知的运行环境。")
    preview = profile == "preview"
    env = load_config_values(preview)
    app.config.update(
        DB_HOST=env.get("DB_HOST", "localhost"),
        DB_PORT=env.get("DB_PORT", "3306"),
        DB_USER=env.get("DB_USER", "root"),
        DB_PASSWORD=env.get("DB_PASSWORD"),
        DB_NAME=env.get("DB_NAME", "retail_inventory"),
        SECRET_KEY=env.get("SECRET_KEY"),
        SESSION_COOKIE_NAME="retail_preview_session" if preview else "retail_session",
        SESSION_COOKIE_HTTPONLY=True,
        SESSION_COOKIE_SAMESITE="Lax",
        SESSION_COOKIE_SECURE=env.get("SESSION_COOKIE_SECURE", "0") == "1",
        PERMANENT_SESSION_LIFETIME=timedelta(hours=8),
        SESSION_REFRESH_EACH_REQUEST=False,
        MAX_CONTENT_LENGTH=64 * 1024,
    )
    if test_config:
        app.config.update(test_config)
    if preview and (
        app.config["DB_NAME"] != "retailpreview"
        or app.config["DB_USER"] != "retailpreview"
        or app.config["DB_HOST"] not in ("localhost", "127.0.0.1", "::1")
        or not app.config["DB_PASSWORD"]
        or not app.config["SECRET_KEY"]
    ):
        raise RuntimeError("请在后端 .env.preview 配置本机 retailpreview 专用库、账号和会话密钥。")
    if not app.config["SECRET_KEY"] or app.config["DB_PASSWORD"] is None:
        raise RuntimeError("请在项目根目录的 .env 或进程环境中设置 SECRET_KEY 和 MYSQL_PASSWORD。")
    try:
        app.config["DB_PORT"] = int(app.config["DB_PORT"])
        if not 1 <= app.config["DB_PORT"] <= 65535:
            raise ValueError
    except (ValueError, TypeError) as error:
        raise RuntimeError("MYSQL_PORT 必须是有效的端口号。") from error

    app.teardown_appcontext(db.close_connection)
    for blueprint in (auth.bp, records.bp, inventory.bp, orders.bp, members.bp, reports.bp):
        app.register_blueprint(blueprint, url_prefix="/api")
    if preview:
        app.register_blueprint(preview_reset.bp, url_prefix="/api")
        app.after_request(preview_reset.stamp_session)

        @app.before_request
        def prepare_preview_request():
            if request.path.startswith("/api/") and request.endpoint != "health":
                preview_reset.begin_request()

    if not preview:
        app.cli.add_command(auth.reset_manager_password)

    @app.get("/api/health")
    def health():
        if preview:
            db.fetch_one("SELECT generation FROM preview_state WHERE singleton=1")
            db.fetch_one("SELECT employee_code FROM retailpreviewseed.employee_account WHERE username='admin123'")
        else:
            db.fetch_one("SELECT 1 AS connected")
        return {"data": {"status": "ok", "database": "connected"}}, 200, {"X-Retail-Profile": profile}

    @app.after_request
    def prevent_cached_api_responses(response):
        if request.path.startswith("/api/"):
            response.headers["Cache-Control"] = "no-store"
        return response

    @app.errorhandler(ApiError)
    def api_error(error):
        return {"error": {"code": error.code, "message": error.message}}, error.status

    @app.errorhandler(MySQLError)
    def database_error(error):
        number = error.args[0] if error.args else None
        if number in (1062, 1205, 1213):
            message = "编码、名称或登录名已存在。" if number == 1062 else "数据正在被修改，请重新查询后重试。"
            if number == 1062 and "uq_customer_phone" in str(error):
                message = "该手机号已关联其他客户档案。"
            return api_error(ApiError("conflict", message, 409))
        if number in (1264, 1366, 1406, 1452, 3819):
            return api_error(ApiError("validation_error", "字段值无效，或关联的档案不存在。", 422))
        app.logger.error("MySQL 请求失败，错误号 %s", number)
        if number in (1040, 1044, 1045, 1049, 2002, 2003, 2006, 2013, 2055):
            return api_error(ApiError(
                "database_unavailable",
                "暂时无法连接数据库。请检查 MySQL 服务、主机和端口、账号密码、数据库名，以及是否已执行初始化 SQL。",
                503,
            ))
        return api_error(ApiError("database_error", "数据库暂时无法完成请求。", 500))

    @app.errorhandler(HTTPException)
    def http_error(error):
        messages = {
            400: ("bad_request", "请求格式无效。"),
            404: ("not_found", "未找到请求的接口或记录。"),
            405: ("method_not_allowed", "该接口不支持此请求方式。"),
            413: ("request_too_large", "请求内容超出大小限制。"),
        }
        status = error.code
        code, message = messages.get(status, ("http_error", "服务暂时无法完成请求。"))
        response = app.json.response({"error": {"code": code, "message": message}})
        response.status_code = status
        if status == 405:
            response.headers["Allow"] = ", ".join(error.valid_methods or [])
        return response

    return app
