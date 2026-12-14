with lines as (
    select
        order_id,
        count(*) as line_count,
        count(*) filter (where not is_invalid_quantity) as valid_line_count,
        round(sum(quantity * unit_price * (1 - coalesce(discount_pct, 0) / 100)), 2) as lines_total
    from {{ ref('stg_order_items') }}
    group by order_id
),

payments as (
    select order_id, sum(amount) as amount_paid
    from {{ ref('stg_payments') }}
    where payment_status = 'successful'
    group by order_id
)

select
    o.order_id,
    o.customer_id,
    o.order_date,
    o.status,
    o.total_amount,
    coalesce(l.lines_total, 0) as lines_total,
    l.order_id is null as has_no_items,
    coalesce(l.valid_line_count, 0) as valid_line_count,
    case
        when abs(o.total_amount - coalesce(l.lines_total, 0)) > 0.05
            then o.total_amount - coalesce(l.lines_total, 0)
        else 0
    end as unexplained_amount,
    p.amount_paid,
    o.total_amount - p.amount_paid as payment_shortfall,
    o.is_date_corrected,
    o.is_negative_total
from {{ ref('stg_orders') }} as o
left join lines as l on o.order_id = l.order_id
left join payments as p on o.order_id = p.order_id
