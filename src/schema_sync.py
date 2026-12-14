"""Keep staging tables in step with the source schema."""
from dataclasses import dataclass

from sqlalchemy import text

LOADED_AT = "_loaded_at"

# Type changes that are safe to apply automatically
SAFE_WIDENINGS = {
    "smallint": {"integer", "bigint", "numeric", "text"},
    "integer": {"bigint", "numeric", "text"},
    "bigint": {"numeric", "text"},
    "real": {"double precision"},
    "date": {"timestamp without time zone", "timestamp with time zone"},
}


def is_safe_widening(old: str, new: str) -> bool:
    if old.startswith("character") and new == "text":
        return True
    return new in SAFE_WIDENINGS.get(old, set())


def record_change(conn, table, change_type, column=None, old_type=None, new_type=None) -> None:
    conn.execute(
        text("""
            INSERT INTO etl.schema_changes
                (table_name, change_type, column_name, old_type, new_type)
            VALUES (:table, :change_type, :column, :old_type, :new_type)
        """),
        {
            "table": table,
            "change_type": change_type,
            "column": column,
            "old_type": old_type,
            "new_type": new_type,
        },
    )


# Custom types land as text, domains as their base type
COLUMNS_SQL = text("""
    SELECT a.attname,
           CASE
               WHEN t.typtype = 'd' THEN format_type(t.typbasetype, t.typtypmod)
               WHEN t.typtype = 'b' THEN format_type(a.atttypid, a.atttypmod)
               ELSE 'text'
           END AS data_type
    FROM pg_attribute a
    JOIN pg_class c ON c.oid = a.attrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_type t ON t.oid = a.atttypid
    WHERE n.nspname = :schema AND c.relname = :table
      AND a.attnum > 0 AND NOT a.attisdropped
    ORDER BY a.attnum
""")

PRIMARY_KEY_SQL = text("""
    SELECT a.attname
    FROM pg_index i
    JOIN pg_class c ON c.oid = i.indrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid AND a.attnum = ANY(i.indkey)
    WHERE n.nspname = :schema AND c.relname = :table AND i.indisprimary
    ORDER BY array_position(i.indkey::int2[], a.attnum)
""")


@dataclass(frozen=True)
class TableMeta:
    name: str
    columns: dict[str, str]
    primary_key: tuple[str, ...]


def quote(identifier: str) -> str:
    return '"' + identifier.replace('"', '""') + '"'


def read_columns(conn, schema: str, table: str) -> dict[str, str]:
    rows = conn.execute(COLUMNS_SQL, {"schema": schema, "table": table})
    return {name: data_type for name, data_type in rows}


def read_table_meta(conn, schema: str, table: str) -> TableMeta:
    columns = read_columns(conn, schema, table)
    if not columns:
        raise ValueError(f"Table {schema}.{table} was not found in the source")

    rows = conn.execute(PRIMARY_KEY_SQL, {"schema": schema, "table": table})
    primary_key = tuple(row[0] for row in rows)
    if not primary_key:
        raise ValueError(f"Table {schema}.{table} has no primary key")

    return TableMeta(table, columns, primary_key)


def create_table_sql(meta: TableMeta, schema: str) -> str:
    definitions = [f"{quote(name)} {data_type}" for name, data_type in meta.columns.items()]
    definitions.append(f"{quote(LOADED_AT)} timestamptz NOT NULL DEFAULT now()")
    definitions.append(f"PRIMARY KEY ({', '.join(quote(c) for c in meta.primary_key)})")
    body = ",\n    ".join(definitions)
    return f"CREATE TABLE {quote(schema)}.{quote(meta.name)} (\n    {body}\n)"


def ensure_table(conn, meta: TableMeta, schema: str, logger) -> bool:
    """Create or evolve a staging table; True means reload every row."""
    conn.execute(text(f"CREATE SCHEMA IF NOT EXISTS {quote(schema)}"))
    existing = read_columns(conn, schema, meta.name)

    if not existing:
        conn.exec_driver_sql(create_table_sql(meta, schema))
        record_change(conn, meta.name, "table_created")
        logger.info("Created table %s.%s", schema, meta.name)
        return True

    changed = {
        name: (existing[name], data_type)
        for name, data_type in meta.columns.items()
        if name in existing and existing[name] != data_type
    }
    unsafe = [
        f"{name}: {old} -> {new}"
        for name, (old, new) in changed.items()
        if not is_safe_widening(old, new)
    ]
    if unsafe:
        raise ValueError(
            f"Unsafe type change in {meta.name} ({'; '.join(unsafe)}). "
            "Review it, then alter or drop the staging table and run again."
        )

    # Fails if a view uses the column: drop the view and rerun
    for name, (old, new) in changed.items():
        conn.exec_driver_sql(
            f"ALTER TABLE {quote(schema)}.{quote(meta.name)} ALTER COLUMN {quote(name)} TYPE {new}"
        )
        record_change(conn, meta.name, "type_widened", name, old, new)
        logger.info("Changed %s.%s from %s to %s", meta.name, name, old, new)

    added = [name for name in meta.columns if name not in existing]
    for name in added:
        conn.exec_driver_sql(
            f"ALTER TABLE {quote(schema)}.{quote(meta.name)} "
            f"ADD COLUMN {quote(name)} {meta.columns[name]}"
        )
        record_change(conn, meta.name, "column_added", name, new_type=meta.columns[name])
        logger.info("Added column %s to %s.%s", name, schema, meta.name)

    # Keep removed columns: dbt may depend on them
    removed = [name for name in existing if name not in meta.columns and name != LOADED_AT]
    for name in removed:
        # Record each removal once
        seen = conn.execute(
            text("""
                SELECT 1 FROM etl.schema_changes
                WHERE table_name = :table AND column_name = :column
                  AND change_type = 'column_removed'
            """),
            {"table": meta.name, "column": name},
        ).first()
        if not seen:
            record_change(conn, meta.name, "column_removed", name, old_type=existing[name])
    if removed:
        logger.warning("No longer in source %s: %s", meta.name, ", ".join(removed))

    return bool(added)
