select
    category_id,
    nullif(trim(category_name), '') as category_name,
    nullif(trim(description), '') as description,
    created_at,
    updated_at,
    _loaded_at
from {{ source('staging', 'categories') }}
