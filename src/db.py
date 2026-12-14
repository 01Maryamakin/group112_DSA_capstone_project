"""Database engines and retry handling."""
import time

import psycopg2
from sqlalchemy import create_engine, exc
from sqlalchemy.engine import URL, Engine
from sqlalchemy.pool import NullPool

from config import DbConfig

CONNECTION_ERRORS = (
    exc.OperationalError,
    exc.InterfaceError,
    psycopg2.OperationalError,
    psycopg2.InterfaceError,
)


def make_engine(db: DbConfig, read_only: bool = False) -> Engine:
    url = URL.create(
        "postgresql+psycopg2",
        username=db.user,
        password=db.password,
        host=db.host,
        port=db.port,
        database=db.name,
    )
    # Close connections after use: the source is shared
    engine = create_engine(
        url,
        poolclass=NullPool,
        connect_args={"sslmode": db.sslmode, "connect_timeout": 20},
    )
    if read_only:
        engine = engine.execution_options(postgresql_readonly=True)
    return engine


def with_retries(action, attempts: int, wait_seconds: float, logger):
    """Retry connection failures only."""
    for attempt in range(1, attempts + 1):
        try:
            return action()
        except CONNECTION_ERRORS as error:
            reason = str(getattr(error, "orig", None) or error).strip()
            logger.warning("Connection error (attempt %s of %s): %s", attempt, attempts, reason)
            if attempt == attempts:
                raise
            time.sleep(wait_seconds)
