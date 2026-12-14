"""Write rows, watermarks and run records to the warehouse."""
from psycopg2.extras import Json, execute_values
from sqlalchemy import text

from schema_sync import LOADED_AT, TableMeta, quote


def upsert_sql(meta: TableMeta, schema: str) -> str:
    target = f"{quote(schema)}.{quote(meta.name)}"
    columns = ", ".join(quote(name) for name in meta.columns)
    conflict = ", ".join(quote(name) for name in meta.primary_key)
    sql = f"INSERT INTO {target} AS t ({columns}) VALUES %s ON CONFLICT ({conflict}) "

    others = [quote(name) for name in meta.columns if name not in meta.primary_key]
    if not others:
        return sql + "DO NOTHING RETURNING 1"

    updates = ", ".join(f"{c} = EXCLUDED.{c}" for c in others)
    old = ", ".join(f"t.{c}::text" for c in others)
    new = ", ".join(f"EXCLUDED.{c}::text" for c in others)
    # Skip unchanged rows
    return (
        sql + f"DO UPDATE SET {updates}, {quote(LOADED_AT)} = now() "
        f"WHERE ROW({old}) IS DISTINCT FROM ROW({new}) RETURNING 1"
    )


def upsert(conn, meta: TableMeta, schema: str, rows: list[tuple]) -> int:
    if not rows:
        return 0

    json_positions = {
        i for i, data_type in enumerate(meta.columns.values()) if data_type in ("json", "jsonb")
    }
    if json_positions:
        rows = [
            tuple(
                Json(value) if i in json_positions and value is not None else value
                for i, value in enumerate(row)
            )
            for row in rows
        ]

    with conn.connection.cursor() as cursor:
        written = execute_values(
            cursor, upsert_sql(meta, schema), rows, page_size=len(rows), fetch=True
        )
    return len(written)


def truncate(conn, schema: str, table: str) -> None:
    conn.execute(text(f"TRUNCATE TABLE {quote(schema)}.{quote(table)}"))


def get_watermark(conn, table: str):
    return conn.execute(
        text("SELECT last_value FROM etl.watermarks WHERE table_name = :table"),
        {"table": table},
    ).scalar()


def save_watermark(conn, table: str, value) -> None:
    conn.execute(
        text("""
            INSERT INTO etl.watermarks (table_name, last_value) VALUES (:table, :value)
            ON CONFLICT (table_name)
            DO UPDATE SET last_value = EXCLUDED.last_value, updated_at = now()
        """),
        {"table": table, "value": value},
    )


def record_run(conn, **values) -> None:
    conn.execute(
        text("""
            INSERT INTO etl.pipeline_run_log
                (run_id, table_name, load_mode, status, rows_read, rows_loaded,
                 started_at, finished_at, error_message)
            VALUES
                (:run_id, :table_name, :load_mode, :status, :rows_read, :rows_loaded,
                 :started_at, clock_timestamp(), :error_message)
        """),
        values,
    )
