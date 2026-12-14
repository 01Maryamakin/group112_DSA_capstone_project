# Warehouse ERD (star schema, `analytics`)

```mermaid
erDiagram
    DIM_CUSTOMER ||--o{ FACT_ORDER_ITEMS : buys
    DIM_PRODUCT  ||--o{ FACT_ORDER_ITEMS : "is sold in"
    DIM_DATE     ||--o{ FACT_ORDER_ITEMS : "ordered on"
    DIM_CUSTOMER ||--o{ FACT_PAYMENTS : pays
    DIM_DATE     ||--o{ FACT_PAYMENTS : "attempted on"

    DIM_CUSTOMER {
        text customer_key PK
        bigint customer_id
        bigint canonical_customer_id
        text first_name
        text last_name
        text full_name
        text email
        text phone
        date signup_date
        boolean is_active
        text city
        text state
        text country
        text region
    }
    DIM_PRODUCT {
        text product_key PK
        bigint product_id
        text sku
        text product_name
        text category_name
        numeric unit_price
        numeric cost_price
        boolean is_cost_missing
        boolean is_active
    }
    DIM_DATE {
        int date_key PK
        date date_day
        int year
        int quarter
        int month
        text month_name
        date month_start
        text day_name
        boolean is_weekend
    }
    FACT_ORDER_ITEMS {
        bigint order_item_id PK
        bigint order_id
        text customer_key FK
        text product_key FK
        int order_date_key FK
        text order_status
        int quantity
        numeric unit_price
        numeric discount_pct
        numeric gross_amount
        numeric net_amount
        numeric cost_amount
        numeric profit_amount
        numeric revenue_amount
        boolean is_revenue
        boolean is_invalid_quantity
        timestamptz source_loaded_at
    }
    FACT_PAYMENTS {
        bigint payment_id PK
        bigint order_id
        text customer_key FK
        int payment_date_key FK
        text payment_method
        text payment_status
        boolean is_successful
        numeric amount
        boolean is_shared_transaction_ref
        timestamptz paid_at
    }
```

## Grain
- `fact_order_items`: one row per order line.
- `fact_payments`: one row per payment attempt.

## Design decision
Customers who registered twice keep one row per `customer_id` in `dim_customer`, with a
`canonical_customer_id` linking them. No records are merged, and lifetime value and
new-versus-returning analysis count them as one person.

## History
Dimensions show current values (SCD Type 1). The fact table keeps the price and discount
charged at the time of sale, so price changes do not rewrite past revenue.
