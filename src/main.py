"""Load source tables into staging: python src/main.py [--full-refresh]"""
import argparse
import sys
import uuid
from datetime import datetime, timedelta, timezone

import load
from config import load_db_config, load_pipeline_config
from control import create_control_tables
from db import make_engine, with_retries
from extract import read_chunks
from logger import get_logger
from schema_sync import ensure_table, read_table_meta


def load_table(source_engine, target_engine, settings, table, run_id, full_refresh, logger):
    # Rows, watermark and run record commit together
    started_at = datetime.now(timezone.utc)
    rows_read = rows_loaded = 0

    with source_engine.connect() as source, target_engine.begin() as target:
        meta = read_table_meta(source, settings.source_schema, table.name)
        if table.cursor and table.cursor not in meta.columns:
            raise ValueError(f"{table.name}: cursor column '{table.cursor}' is not in the source")

        reload_all = ensure_table(target, meta, settings.target_schema, logger)
        replace = full_refresh or table.mode == "full"

        watermark = None
        if not (replace or reload_all):
            watermark = load.get_watermark(target, table.name)
        since = None
        if watermark is not None:
            since = watermark - timedelta(minutes=settings.lookback_minutes)

        if replace:
            load.truncate(target, settings.target_schema, table.name)

        logger.info("%s: reading %s", table.name, f"rows after {since}" if since else "all rows")
        newest = watermark
        cursor_position = list(meta.columns).index(table.cursor) if table.cursor else None

        for rows in read_chunks(
            source, meta, settings.source_schema, settings.chunk_size, table.cursor, since
        ):
            rows_read += len(rows)
            rows_loaded += load.upsert(target, meta, settings.target_schema, rows)
            if cursor_position is not None:
                seen = [row[cursor_position] for row in rows if row[cursor_position] is not None]
                if seen:
                    newest = max(seen) if newest is None else max(newest, max(seen))

        if table.mode == "incremental" and newest is not None:
            load.save_watermark(target, table.name, newest)

        load.record_run(
            target,
            run_id=run_id,
            table_name=table.name,
            load_mode=table.mode,
            status="success",
            rows_read=rows_read,
            rows_loaded=rows_loaded,
            started_at=started_at,
            error_message=None,
        )

    logger.info("%s: read %s, loaded %s", table.name, rows_read, rows_loaded)


def record_failure(target_engine, run_id, table, started_at, error, logger):
    try:
        with target_engine.begin() as target:
            load.record_run(
                target,
                run_id=run_id,
                table_name=table.name,
                load_mode=table.mode,
                status="failed",
                rows_read=0,
                rows_loaded=0,
                started_at=started_at,
                error_message=str(error)[:2000],
            )
    except Exception:
        logger.error("Could not record the failure in the warehouse; see this log file")


def main() -> int:
    parser = argparse.ArgumentParser(description="Load source tables into staging.")
    parser.add_argument("--full-refresh", action="store_true", help="empty and reload every table")
    args = parser.parse_args()

    logger = get_logger()
    run_id = str(uuid.uuid4())
    logger.info("Run %s started", run_id)

    try:
        settings = load_pipeline_config()
        source_engine = make_engine(load_db_config("SOURCE", "require"), read_only=True)
        target_engine = make_engine(load_db_config("WAREHOUSE", "prefer"))
        with_retries(
            lambda: create_control_tables(target_engine),
            settings.max_retries,
            settings.retry_wait_seconds,
            logger,
        )
    except Exception:
        logger.exception("Run %s failed during setup", run_id)
        return 1

    for table in settings.tables:
        started_at = datetime.now(timezone.utc)
        try:
            with_retries(
                lambda: load_table(
                    source_engine, target_engine, settings, table,
                    run_id, args.full_refresh, logger,
                ),
                settings.max_retries,
                settings.retry_wait_seconds,
                logger,
            )
        except Exception as error:
            logger.exception("Run %s failed on table %s", run_id, table.name)
            record_failure(target_engine, run_id, table, started_at, error, logger)
            return 1

    logger.info("Run %s finished successfully", run_id)
    return 0


if __name__ == "__main__":
    sys.exit(main())
