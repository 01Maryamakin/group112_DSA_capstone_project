"""Bookkeeping tables for the pipeline."""
from sqlalchemy import text

STATEMENTS = (
    "CREATE SCHEMA IF NOT EXISTS etl",
    """
    CREATE TABLE IF NOT EXISTS etl.watermarks (
        table_name  text PRIMARY KEY,
        last_value  timestamptz NOT NULL,
        updated_at  timestamptz NOT NULL DEFAULT now()
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS etl.pipeline_run_log (
        log_id        bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        run_id        text NOT NULL,
        table_name    text NOT NULL,
        load_mode     text NOT NULL,
        status        text NOT NULL,
        rows_read     bigint NOT NULL DEFAULT 0,
        rows_loaded   bigint NOT NULL DEFAULT 0,
        started_at    timestamptz NOT NULL,
        finished_at   timestamptz NOT NULL DEFAULT now(),
        error_message text
    )
    """,
    """
    CREATE TABLE IF NOT EXISTS etl.schema_changes (
        change_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
        table_name   text NOT NULL,
        change_type  text NOT NULL,
        column_name  text,
        old_type     text,
        new_type     text,
        detected_at  timestamptz NOT NULL DEFAULT now()
    )
    """,
)


def create_control_tables(engine) -> None:
    with engine.begin() as conn:
        for statement in STATEMENTS:
            conn.execute(text(statement))
