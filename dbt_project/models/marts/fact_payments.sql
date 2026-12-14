select
    p.payment_id,
    p.order_id,
    md5(o.customer_id::text) as customer_key,
    to_char(p.created_at at time zone '{{ var("report_timezone") }}', 'YYYYMMDD')::int as payment_date_key,
    p.payment_method,
    p.payment_status,
    p.payment_status = 'successful' as is_successful,
    p.amount,
    p.is_shared_transaction_ref,
    p.paid_at
from {{ ref('stg_payments') }} as p
inner join {{ ref('stg_orders') }} as o on p.order_id = o.order_id
