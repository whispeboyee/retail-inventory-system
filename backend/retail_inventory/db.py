from contextlib import contextmanager

import pymysql
from flask import current_app, g
from pymysql.cursors import DictCursor


def get_connection():
    if "db" not in g:
        config = current_app.config
        g.db = pymysql.connect(
            host=config["DB_HOST"],
            port=config["DB_PORT"],
            user=config["DB_USER"],
            password=config["DB_PASSWORD"],
            database=config["DB_NAME"],
            charset="utf8mb4",
            cursorclass=DictCursor,
            autocommit=False,
            connect_timeout=4,
            read_timeout=8,
            write_timeout=8,
        )
        # MySQL on Windows may have no named time-zone tables.
        with g.db.cursor() as cursor:
            cursor.execute("SET SESSION time_zone = %s", ("+08:00",))
    return g.db


def close_connection(_error=None):
    connection = g.pop("db", None)
    if connection is not None and connection.open:
        connection.close()


def fetch_one(sql, params=()):
    with get_connection().cursor() as cursor:
        cursor.execute(sql, params)
        return cursor.fetchone()


def fetch_all(sql, params=()):
    with get_connection().cursor() as cursor:
        cursor.execute(sql, params)
        return cursor.fetchall()


def execute(sql, params=()):
    with get_connection().cursor() as cursor:
        return cursor.execute(sql, params)


@contextmanager
def transaction():
    connection = get_connection()
    try:
        yield
        connection.commit()
    except Exception:
        if connection.open:
            try:
                connection.rollback()
            except pymysql.MySQLError:
                current_app.logger.warning("MySQL 连接中断，无法确认回滚结果。")
        raise
