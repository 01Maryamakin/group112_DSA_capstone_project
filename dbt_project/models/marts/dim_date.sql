with activity as (
    select (order_date at time zone '{{ var("report_timezone") }}')::date as day
    from {{ ref('stg_orders') }}
    union all
    select (created_at at time zone '{{ var("report_timezone") }}')::date
    from {{ ref('stg_payments') }}
),

days as (
    select generate_series(min(day)::timestamp, max(day)::timestamp, interval '1 day')::date as date_day
    from activity
)

select
    to_char(date_day, 'YYYYMMDD')::int as date_key,
    date_day,
    extract(year from date_day)::int as year,
    extract(quarter from date_day)::int as quarter,
    extract(month from date_day)::int as month,
    to_char(date_day, 'FMMonth') as month_name,
    date_trunc('month', date_day)::date as month_start,
    to_char(date_day, 'FMDay') as day_name,
    extract(isodow from date_day) in (6, 7) as is_weekend
from days
