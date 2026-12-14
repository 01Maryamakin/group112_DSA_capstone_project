# Online Retail Data Platform (Group 112)

Loads an online shop's PostgreSQL database into a warehouse and models it as a star schema.

## Architecture

```mermaid
flowchart LR
    S[("Source: Supabase<br/>schema shop (read only)")]
    P["Python extract and load<br/>src/main.py"]
    R[("Warehouse: staging<br/>raw copies")]
    E[("Warehouse: etl<br/>watermarks, run log, schema changes")]
    V["dbt staging and intermediate<br/>stg_*, int_*"]
    M[("Warehouse: analytics<br/>facts and dimensions")]
    Q["sql/analysis_queries.sql"]
    S --> P --> R --> V --> M --> Q
    P --> E
```

## Why Python
We chose Python over Airbyte because the warehouse runs on a local machine, which Airbyte
Cloud cannot reach without extra networking, and it gives us control of schema changes.

## Setup (Windows Command Prompt)

Needs Python 3.11 or later, PostgreSQL and Git. If `psql` is not found, add PostgreSQL's
`bin` folder to your PATH (for example `C:\Program Files\PostgreSQL\18\bin`).

```bat
git clone <your-repo-url>
cd <repo-folder>
python -m venv capstone_venv
capstone_venv\Scripts\activate.bat
python -m pip install -r requirements.txt
copy .env.example .env
```

Fill in `.env` (use the source session pooler details), then create the warehouse database
using the name in `WAREHOUSE_DB_NAME`:

```bat
psql -U postgres -h localhost -c "CREATE DATABASE retail_dw;"
```

## Run

The Python pipeline and dbt both read `.env` themselves, so nothing needs loading by hand.

```bat
python src/main.py
cd dbt_project
dbt build
dbt docs generate
dbt docs serve
cd ..
```

### Analysis queries
Open `sql/analysis_queries.sql` in pgAdmin or DBeaver, connected to the warehouse database,
and run one query at a time:
- **pgAdmin:** highlight a query in the Query Tool and press F5.
- **DBeaver:** click inside a query and press Ctrl+Enter.

Or run all five with `psql` (use your own user and database name):

```bat
psql -h localhost -U postgres -d retail_dw -f sql/analysis_queries.sql
```

`python src/main.py --full-refresh` empties and reloads every staging table. After changing
a dbt business rule, run `dbt build --full-refresh`.

Unit tests: `python -m pytest`

## Extract and load
- Settings are in `config/pipeline.toml`; passwords are only in `.env`.
- `products` and `categories` load in full. The other five tables load incrementally on
  `updated_at`, from a stored watermark less a 10 minute overlap.
- Upserts on the primary key make re-runs safe, and unchanged rows are not rewritten.
- Rows are read in chunks with a server-side cursor.

### Schema changes
Staging tables are created from the source's column metadata, so there is no hand-written
`warehouse_ddl.sql`; `sql/warehouse_ddl.sql` is a generated reference copy of the table
definitions that the pipeline does not run. New columns are added, safe type widenings applied, other type changes
stop the run, and removed columns are kept. Changes are recorded in `etl.schema_changes`.
PostgreSQL will not change the type of a column that a dbt view uses: drop the view, rerun
the load, then rerun `dbt build`.

## Run records, failures and recovery
- Every run writes to `logs/pipeline.log` and `etl.pipeline_run_log`.
- Connection failures are tried 3 times, 5 seconds apart.
- Each table's rows, watermark and log record commit together. A failed table rolls back,
  so running the pipeline again recovers it.

To show a failure and recovery:

```bat
set "SOURCE_DB_PORT=1"
python src/main.py
set "SOURCE_DB_PORT="
python src/main.py
```

## Data model
See [the warehouse ERD and grain](docs/warehouse_erd.md) and the
[Data Quality Report](docs/data_quality.md).

```mermaid
erDiagram
    DIM_CUSTOMER ||--o{ FACT_ORDER_ITEMS : buys
    DIM_PRODUCT  ||--o{ FACT_ORDER_ITEMS : "is sold in"
    DIM_DATE     ||--o{ FACT_ORDER_ITEMS : "ordered on"
    DIM_CUSTOMER ||--o{ FACT_PAYMENTS : pays
    DIM_DATE     ||--o{ FACT_PAYMENTS : "attempted on"
```

## Lineage
![dbt lineage graph](docs/dbt-dag.png)
