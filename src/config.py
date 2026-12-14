"""Settings from .env and TOML."""
import os
import tomllib
from dataclasses import dataclass
from pathlib import Path

from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[1]
CONFIG_PATH = ROOT / "config" / "pipeline.toml"
LOG_DIR = ROOT / "logs"

load_dotenv(ROOT / ".env")


@dataclass(frozen=True)
class TableConfig:
    name: str
    mode: str
    cursor: str | None = None


@dataclass(frozen=True)
class PipelineConfig:
    source_schema: str
    target_schema: str
    chunk_size: int
    max_retries: int
    retry_wait_seconds: float
    lookback_minutes: int
    tables: tuple[TableConfig, ...]


@dataclass(frozen=True)
class DbConfig:
    host: str
    port: int
    name: str
    user: str
    password: str
    sslmode: str


def load_pipeline_config(path: Path = CONFIG_PATH) -> PipelineConfig:
    with open(path, "rb") as handle:
        raw = tomllib.load(handle)

    tables = tuple(TableConfig(**table) for table in raw["tables"])
    for table in tables:
        if table.mode not in ("full", "incremental"):
            raise ValueError(f"{table.name}: mode must be 'full' or 'incremental'")
        if table.mode == "incremental" and not table.cursor:
            raise ValueError(f"{table.name}: incremental tables need a cursor column")

    return PipelineConfig(tables=tables, **raw["pipeline"])


def load_db_config(prefix: str, default_sslmode: str) -> DbConfig:
    keys = ("HOST", "PORT", "NAME", "USER", "PASSWORD")
    missing = [f"{prefix}_DB_{key}" for key in keys if not os.getenv(f"{prefix}_DB_{key}")]
    if missing:
        raise ValueError(f"Missing settings in .env: {', '.join(missing)}")

    host, port, name, user, password = (os.environ[f"{prefix}_DB_{key}"] for key in keys)
    sslmode = os.getenv(f"{prefix}_DB_SSLMODE", default_sslmode)
    return DbConfig(host, int(port), name, user, password, sslmode)
