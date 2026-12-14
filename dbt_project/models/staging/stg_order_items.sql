select
    order_item_id,
    order_id,
    product_id,
    quantity,
    unit_price,
    discount_pct,
    coalesce(quantity <= 0, true) as is_invalid_quantity,
    created_at,
    updated_at,
    _loaded_at
from {{ source('staging', 'order_items') }}
