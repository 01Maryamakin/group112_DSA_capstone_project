# Data Quality Report

Counts are from the load of 14 December 2026. `categories` had no issues, and no child
record was missing its parent.

| # | Table | Problem | Rows | Handling |
|---|---|---|---|---|
| 1 | products | Missing cost price | 5 | Left null, flagged `is_cost_missing`; profit is null |
| 2 | customers | Missing email / phone | 15 / 12 | Left null |
| 3 | customers | First name all capitals or lowercase | 10 | Proper case on first and last names |
| 4 | customers | Same email and phone under two IDs | 10 pairs | Both kept, linked by `canonical_customer_id`, counted as one person |
| 5 | addresses | `postal_code` always empty | 465 | Kept in staging, left out of dimensions |
| 6 | orders | `completed` also written `Completed`, `COMPLETE` | 137 | Standardised to `completed` |
| 7 | orders | Negative total | 1 | Kept, flagged `is_negative_total` |
| 8 | orders | Total 1,500 above the sum of its lines | 7 | Kept; difference in `unexplained_amount`; not counted as revenue |
| 9 | orders | No order lines, total 0 | 15 | Kept in staging, flagged `has_no_items`, not counted as purchases |
| 10 | orders | Order date after the record was created | 10 | `created_at` used; original in `source_order_date` |
| 11 | order_items | Quantity of -1 | 5 | Kept, flagged, excluded from revenue |
| 12 | order_items | Identical lines | 8 pairs | Both kept, as order totals include both |
| 13 | payments | One transaction reference on 7 different orders | 7 | Set to null, flagged |
| 14 | payments | Several attempts per order | 99 orders | Expected behaviour; all kept |
| 15 | payments | Orders with no payment | 16 | No change |
| 16 | payments | Successful payment 500 below the order total | 7 | Kept as paid; difference in `payment_shortfall` |

## Revenue rule
Revenue is the discounted value of valid order lines on `completed` and `shipped` orders.
It excludes `pending`, `processing`, `cancelled` and `refunded` orders.

## Open questions for the business
- What is the extra 1,500 on every 200th order? A delivery or service fee?
- Why were seven payments 500 short of the order total?
- Are negative quantities returns?

## Limitations
- Proper casing would change a name such as `McDonald` to `Mcdonald`.
- Rows deleted in the source are not removed from incrementally loaded tables.
