-- One address per customer: default first, then newest
with address as (
    select distinct on (customer_id) customer_id, city, state, country
    from {{ ref('stg_addresses') }}
    order by customer_id, is_default desc, updated_at desc, address_id
)

select
    md5(c.customer_id::text) as customer_key,
    c.customer_id,
    c.canonical_customer_id,
    c.first_name,
    c.last_name,
    concat_ws(' ', c.first_name, c.last_name) as full_name,
    c.email,
    c.phone,
    c.signup_date,
    c.is_active,
    a.city,
    a.state,
    a.country,
    r.region
from {{ ref('stg_customers') }} as c
left join address as a on c.customer_id = a.customer_id
left join {{ ref('state_regions') }} as r on a.state = r.state
