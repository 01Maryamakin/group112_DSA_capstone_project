with cleaned as (
    select
        customer_id,
        initcap(nullif(trim(first_name), '')) as first_name,
        initcap(nullif(trim(last_name), '')) as last_name,
        lower(nullif(trim(email), '')) as email,
        nullif(trim(phone), '') as phone,
        signup_date,
        is_active,
        created_at,
        updated_at,
        _loaded_at
    from {{ source('staging', 'customers') }}
)

select
    *,
    -- Records sharing an email count as one person
    case
        when email is null then customer_id
        else min(customer_id) over (partition by email)
    end as canonical_customer_id
from cleaned
