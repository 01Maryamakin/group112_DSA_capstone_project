import logging

import psycopg2
import pytest

from config import load_pipeline_config
from db import with_retries
from load import upsert_sql
from schema_sync import TableMeta, create_table_sql, is_safe_widening

META = TableMeta("orders", {"order_id": "bigint", "status": "text"}, ("order_id",))
LOGGER = logging.getLogger("test")


def test_config_lists_all_seven_tables():
    names = {table.name for table in load_pipeline_config().tables}
    assert names == {
        "categories", "customers", "addresses", "products",
        "orders", "order_items", "payments",
    }


def test_create_table_uses_source_types_and_key():
    sql = create_table_sql(META, "staging")
    assert '"order_id" bigint' in sql
    assert 'PRIMARY KEY ("order_id")' in sql


def test_only_widening_type_changes_are_automatic():
    assert is_safe_widening("integer", "bigint")
    assert is_safe_widening("character varying(20)", "text")
    assert not is_safe_widening("bigint", "integer")
    assert not is_safe_widening("text", "integer")


def test_upsert_updates_only_changed_rows():
    sql = upsert_sql(META, "staging")
    assert 'ON CONFLICT ("order_id")' in sql
    assert "IS DISTINCT FROM" in sql


def test_connection_errors_are_retried():
    calls = []

    def flaky():
        calls.append(1)
        if len(calls) < 3:
            raise psycopg2.OperationalError("connection dropped")
        return "ok"

    assert with_retries(flaky, 3, 0, LOGGER) == "ok"
    assert len(calls) == 3


def test_other_errors_are_not_retried():
    calls = []

    def broken():
        calls.append(1)
        raise ValueError("bad data")

    with pytest.raises(ValueError):
        with_retries(broken, 3, 0, LOGGER)
    assert len(calls) == 1
