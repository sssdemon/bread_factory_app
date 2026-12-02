import os
import psycopg2
from psycopg2.extras import RealDictCursor


def get_connection():
    return psycopg2.connect(
        host=os.getenv("DB_HOST", "127.0.0.1"),
        port=os.getenv("DB_PORT", "5432"),
        dbname=os.getenv("DB_NAME", "bread_factory_rz"),
        user=os.getenv("DB_USER", "postgres"),
        password=os.getenv("DB_PASSWORD", ""),
    )


def fetch_all(query: str, params=()):
    """Выполняет SELECT только к VIEW или функциям и возвращает список словарей."""
    conn = get_connection()
    try:
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute(query, params)
            return cur.fetchall()
    finally:
        conn.close()


def fetch_scalar(query: str, params=()):
    """Выполняет вызов скалярной функции и возвращает одно значение."""
    conn = get_connection()
    try:
        with conn.cursor() as cur:
            cur.execute(query, params)
            row = cur.fetchone()
            return row[0] if row else None
    finally:
        conn.close()


def call_procedure(proc_sql: str, params=()):
    """Выполняет CALL хранимой процедуры с управлением транзакцией (commit / rollback)."""
    conn = get_connection()
    try:
        with conn.cursor() as cur:
            cur.execute(proc_sql, params)
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()
        