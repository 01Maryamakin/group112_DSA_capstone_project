with payments as (
    select * from {{ source('staging', 'payments') }}
),

-- A reference used by several orders is a placeholder
shared_refs as (
    select transaction_ref
    from payments
    where transaction_ref is not null
    group by transaction_ref
    having count(distinct order_id) > 1
)

select
    p.payment_id,
    p.order_id,
    lower(nullif(trim(p.payment_method), '')) as payment_method,
    lower(nullif(trim(p.payment_status), '')) as payment_status,
    p.amount,
    case when s.transaction_ref is null then nullif(trim(p.transaction_ref), '') end as transaction_ref,
    s.transaction_ref is not null as is_shared_transaction_ref,
    p.paid_at,
    p.created_at,
    p.updated_at,
    p._loaded_at
from payments as p
left join shared_refs as s on p.transaction_ref = s.transaction_ref
