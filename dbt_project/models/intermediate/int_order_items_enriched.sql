with lines as (
    select
        i.order_item_id,
        i.order_id,
        i.product_id,
        o.customer_id,
        o.order_date,
        o.status as order_status,
        i.quantity,
        i.unit_price,
        i.discount_pct,
        i.is_invalid_quantity,
        p.cost_price,
        round(i.quantity * i.unit_price, 2) as gross_amount,
        round(i.quantity * i.unit_price * (1 - coalesce(i.discount_pct, 0) / 100), 2) as net_amount,
        greatest(i._loaded_at, o._loaded_at) as source_loaded_at
    from {{ ref('stg_order_items') }} as i
    inner join {{ ref('stg_orders') }} as o on i.order_id = o.order_id
    left join {{ ref('stg_products') }} as p on i.product_id = p.product_id
),

flagged as (
    select
        *,
        order_status in ('{{ var("revenue_statuses") | join("', '") }}')
            and not is_invalid_quantity as is_revenue
    from lines
)

select
    *,
    case when is_revenue then net_amount else 0 end as revenue_amount,
    round(quantity * cost_price, 2) as cost_amount,
    net_amount - round(quantity * cost_price, 2) as profit_amount
from flagged
