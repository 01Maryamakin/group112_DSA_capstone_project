select
    product_id,
    category_id,
    nullif(trim(sku), '') as sku,
    nullif(trim(product_name), '') as product_name,
    unit_price,
    cost_price,
    cost_price is null as is_cost_missing,
    is_active,
    created_at,
    updated_at,
    _loaded_at
from {{ source('staging', 'products') }}
