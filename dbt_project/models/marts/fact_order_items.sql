{{
    config(
        materialized='incremental',
        unique_key='order_item_id',
        incremental_strategy='delete+insert',
        on_schema_change='append_new_columns'
    )
}}

select
    order_item_id,
    order_id,
    md5(customer_id::text) as customer_key,
    md5(product_id::text) as product_key,
    to_char(order_date at time zone '{{ var("report_timezone") }}', 'YYYYMMDD')::int as order_date_key,
    order_status,
    quantity,
    unit_price,
    discount_pct,
    gross_amount,
    net_amount,
    cost_amount,
    profit_amount,
    revenue_amount,
    is_revenue,
    is_invalid_quantity,
    source_loaded_at
from {{ ref('int_order_items_enriched') }}

{% if is_incremental() %}
where source_loaded_at > (select coalesce(max(source_loaded_at), '1900-01-01') from {{ this }})
{% endif %}
