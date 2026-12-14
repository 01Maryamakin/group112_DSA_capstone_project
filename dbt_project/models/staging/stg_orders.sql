select
    order_id,
    customer_id,
    shipping_address_id,
    order_date as source_order_date,
    least(order_date, created_at) as order_date,
    coalesce(order_date > created_at, false) as is_date_corrected,
    case lower(trim(status))
        when 'complete' then 'completed'
        else lower(trim(status))
    end as status,
    total_amount,
    coalesce(total_amount < 0, false) as is_negative_total,
    created_at,
    updated_at,
    _loaded_at
from {{ source('staging', 'orders') }}
