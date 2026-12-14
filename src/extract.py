"""Read rows from the source in chunks."""
from sqlalchemy import text

from schema_sync import TableMeta, quote


def read_chunks(conn, meta: TableMeta, schema: str, chunk_size: int, cursor=None, since=None):
    columns = ", ".join(quote(name) for name in meta.columns)
    query = f"SELECT {columns} FROM {quote(schema)}.{quote(meta.name)}"
    params = {}
    if since is not None:
        query += f" WHERE {quote(cursor)} > :since OR {quote(cursor)} IS NULL"
        params["since"] = since

    # Server-side cursor keeps memory flat
    result = conn.execution_options(stream_results=True, max_row_buffer=chunk_size).execute(
        text(query), params
    )
    for partition in result.partitions(chunk_size):
        yield [tuple(row) for row in partition]
