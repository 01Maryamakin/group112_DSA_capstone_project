-- Q1. Monthly revenue against the previous month
-- Result: Revenue grew from Feb (2.9m) to a peak in Oct (8.3m); Jan and Nov are part months (data runs 28 Jan to 23 Nov 2026).
with monthly as (
    select d.month_start, sum(f.revenue_amount) as revenue
    from analytics.fact_order_items as f
    join analytics.dim_date as d on f.order_date_key = d.date_key
    group by d.month_start
)
select
    month_start,
    revenue,
    lag(revenue) over (order by month_start) as previous_month,
    round(100 * (revenue / nullif(lag(revenue) over (order by month_start), 0) - 1), 1) as change_pct
from monthly
order by month_start;

-- Q2. Top 5 products by revenue in each category
-- Result: Smart Watch (3.8m), Blender (2.9m) and Canvas Sneakers (2.2m) are the strongest category leaders.
with product_revenue as (
    select p.category_name, p.product_name, sum(f.revenue_amount) as revenue
    from analytics.fact_order_items as f
    join analytics.dim_product as p on f.product_key = p.product_key
    group by p.category_name, p.product_name
),
ranked as (
    select
        *,
        row_number() over (partition by category_name order by revenue desc, product_name) as position
    from product_revenue
)
select category_name, position, product_name, revenue
from ranked
where position <= 5
order by category_name, position;

-- Q3. Customer lifetime value and tier
-- Result: The top third (Gold, 100 customers) brings in 58% of revenue; Bronze brings in 12%.
with lifetime as (
    select
        c.canonical_customer_id,
        coalesce(sum(f.revenue_amount), 0) as lifetime_value
    from analytics.dim_customer as c
    left join analytics.fact_order_items as f on c.customer_key = f.customer_key
    group by c.canonical_customer_id
),
tiered as (
    select
        *,
        ntile(3) over (order by lifetime_value desc, canonical_customer_id) as third
    from lifetime
)
select
    t.canonical_customer_id,
    c.full_name,
    t.lifetime_value,
    case t.third when 1 then 'Gold' when 2 then 'Silver' else 'Bronze' end as tier
from tiered as t
join analytics.dim_customer as c on t.canonical_customer_id = c.customer_id
order by t.lifetime_value desc;

-- Q4. Payment success rate by method
-- Result: Success rates are close (75% to 80%); pay on delivery and bank transfer lead, card is lowest.
select
    payment_method,
    count(*) as attempts,
    count(*) filter (where is_successful) as successful,
    round(100.0 * count(*) filter (where is_successful) / count(*), 1) as success_rate_pct
from analytics.fact_payments
group by payment_method
order by success_rate_pct desc;

-- Q5. New and returning customers each month
-- Result: Returning customers have outnumbered new ones since May, reaching 70 of 85 buyers in November.
with purchases as (
    select distinct c.canonical_customer_id, d.month_start
    from analytics.fact_order_items as f
    join analytics.dim_customer as c on f.customer_key = c.customer_key
    join analytics.dim_date as d on f.order_date_key = d.date_key
    where f.is_revenue
),
labelled as (
    select
        month_start,
        month_start = min(month_start) over (partition by canonical_customer_id) as is_new
    from purchases
)
select
    month_start,
    count(*) filter (where is_new) as new_customers,
    count(*) filter (where not is_new) as returning_customers
from labelled
group by month_start
order by month_start;
