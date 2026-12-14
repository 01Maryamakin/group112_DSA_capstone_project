--
-- PostgreSQL database dump
--

\restrict ESVieqYZiafN9xAv316zW3kL2YfnRe0oEfxNbkStPhdM3UnC7SAzAlRPsLBxyxa

-- Dumped from database version 18.6
-- Dumped by pg_dump version 18.6

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: analytics; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA analytics;


--
-- Name: etl; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA etl;


--
-- Name: staging; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA staging;


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: dim_customer; Type: TABLE; Schema: analytics; Owner: -
--

CREATE TABLE analytics.dim_customer (
    customer_key text,
    customer_id bigint,
    canonical_customer_id bigint,
    first_name text,
    last_name text,
    full_name text,
    email text,
    phone text,
    signup_date date,
    is_active boolean,
    city text,
    state text,
    country text,
    region text
);


--
-- Name: dim_date; Type: TABLE; Schema: analytics; Owner: -
--

CREATE TABLE analytics.dim_date (
    date_key integer,
    date_day date,
    year integer,
    quarter integer,
    month integer,
    month_name text,
    month_start date,
    day_name text,
    is_weekend boolean
);


--
-- Name: dim_product; Type: TABLE; Schema: analytics; Owner: -
--

CREATE TABLE analytics.dim_product (
    product_key text,
    product_id bigint,
    sku text,
    product_name text,
    category_name text,
    unit_price numeric(12,2),
    cost_price numeric(12,2),
    is_cost_missing boolean,
    is_active boolean
);


--
-- Name: fact_order_items; Type: TABLE; Schema: analytics; Owner: -
--

CREATE TABLE analytics.fact_order_items (
    order_item_id bigint,
    order_id bigint,
    customer_key text,
    product_key text,
    order_date_key integer,
    order_status text,
    quantity integer,
    unit_price numeric(12,2),
    discount_pct numeric(5,2),
    gross_amount numeric,
    net_amount numeric,
    cost_amount numeric,
    profit_amount numeric,
    revenue_amount numeric,
    is_revenue boolean,
    is_invalid_quantity boolean,
    source_loaded_at timestamp with time zone
);


--
-- Name: fact_payments; Type: TABLE; Schema: analytics; Owner: -
--

CREATE TABLE analytics.fact_payments (
    payment_id bigint,
    order_id bigint,
    customer_key text,
    payment_date_key integer,
    payment_method text,
    payment_status text,
    is_successful boolean,
    amount numeric(12,2),
    is_shared_transaction_ref boolean,
    paid_at timestamp with time zone
);


--
-- Name: order_items; Type: TABLE; Schema: staging; Owner: -
--

CREATE TABLE staging.order_items (
    order_item_id bigint NOT NULL,
    order_id bigint,
    product_id bigint,
    quantity integer,
    unit_price numeric(12,2),
    discount_pct numeric(5,2),
    created_at timestamp with time zone,
    updated_at timestamp with time zone,
    _loaded_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: stg_order_items; Type: VIEW; Schema: analytics; Owner: -
--

CREATE VIEW analytics.stg_order_items AS
 SELECT order_item_id,
    order_id,
    product_id,
    quantity,
    unit_price,
    discount_pct,
    COALESCE((quantity <= 0), true) AS is_invalid_quantity,
    created_at,
    updated_at,
    _loaded_at
   FROM staging.order_items;


--
-- Name: orders; Type: TABLE; Schema: staging; Owner: -
--

CREATE TABLE staging.orders (
    order_id bigint NOT NULL,
    customer_id bigint,
    shipping_address_id bigint,
    order_date timestamp with time zone,
    status text,
    total_amount numeric(12,2),
    created_at timestamp with time zone,
    updated_at timestamp with time zone,
    _loaded_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: stg_orders; Type: VIEW; Schema: analytics; Owner: -
--

CREATE VIEW analytics.stg_orders AS
 SELECT order_id,
    customer_id,
    shipping_address_id,
    order_date AS source_order_date,
    LEAST(order_date, created_at) AS order_date,
    COALESCE((order_date > created_at), false) AS is_date_corrected,
        CASE lower(TRIM(BOTH FROM status))
            WHEN 'complete'::text THEN 'completed'::text
            ELSE lower(TRIM(BOTH FROM status))
        END AS status,
    total_amount,
    COALESCE((total_amount < (0)::numeric), false) AS is_negative_total,
    created_at,
    updated_at,
    _loaded_at
   FROM staging.orders;


--
-- Name: products; Type: TABLE; Schema: staging; Owner: -
--

CREATE TABLE staging.products (
    product_id bigint NOT NULL,
    category_id integer,
    sku text,
    product_name text,
    unit_price numeric(12,2),
    cost_price numeric(12,2),
    is_active boolean,
    created_at timestamp with time zone,
    updated_at timestamp with time zone,
    _loaded_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: stg_products; Type: VIEW; Schema: analytics; Owner: -
--

CREATE VIEW analytics.stg_products AS
 SELECT product_id,
    category_id,
    NULLIF(TRIM(BOTH FROM sku), ''::text) AS sku,
    NULLIF(TRIM(BOTH FROM product_name), ''::text) AS product_name,
    unit_price,
    cost_price,
    (cost_price IS NULL) AS is_cost_missing,
    is_active,
    created_at,
    updated_at,
    _loaded_at
   FROM staging.products;


--
-- Name: int_order_items_enriched; Type: VIEW; Schema: analytics; Owner: -
--

CREATE VIEW analytics.int_order_items_enriched AS
 WITH lines AS (
         SELECT i.order_item_id,
            i.order_id,
            i.product_id,
            o.customer_id,
            o.order_date,
            o.status AS order_status,
            i.quantity,
            i.unit_price,
            i.discount_pct,
            i.is_invalid_quantity,
            p.cost_price,
            round(((i.quantity)::numeric * i.unit_price), 2) AS gross_amount,
            round((((i.quantity)::numeric * i.unit_price) * ((1)::numeric - (COALESCE(i.discount_pct, (0)::numeric) / (100)::numeric))), 2) AS net_amount,
            GREATEST(i._loaded_at, o._loaded_at) AS source_loaded_at
           FROM ((analytics.stg_order_items i
             JOIN analytics.stg_orders o ON ((i.order_id = o.order_id)))
             LEFT JOIN analytics.stg_products p ON ((i.product_id = p.product_id)))
        ), flagged AS (
         SELECT lines.order_item_id,
            lines.order_id,
            lines.product_id,
            lines.customer_id,
            lines.order_date,
            lines.order_status,
            lines.quantity,
            lines.unit_price,
            lines.discount_pct,
            lines.is_invalid_quantity,
            lines.cost_price,
            lines.gross_amount,
            lines.net_amount,
            lines.source_loaded_at,
            ((lines.order_status = ANY (ARRAY['completed'::text, 'shipped'::text])) AND (NOT lines.is_invalid_quantity)) AS is_revenue
           FROM lines
        )
 SELECT order_item_id,
    order_id,
    product_id,
    customer_id,
    order_date,
    order_status,
    quantity,
    unit_price,
    discount_pct,
    is_invalid_quantity,
    cost_price,
    gross_amount,
    net_amount,
    source_loaded_at,
    is_revenue,
        CASE
            WHEN is_revenue THEN net_amount
            ELSE (0)::numeric
        END AS revenue_amount,
    round(((quantity)::numeric * cost_price), 2) AS cost_amount,
    (net_amount - round(((quantity)::numeric * cost_price), 2)) AS profit_amount
   FROM flagged;


--
-- Name: payments; Type: TABLE; Schema: staging; Owner: -
--

CREATE TABLE staging.payments (
    payment_id bigint NOT NULL,
    order_id bigint,
    payment_method text,
    payment_status text,
    amount numeric(12,2),
    transaction_ref text,
    paid_at timestamp with time zone,
    created_at timestamp with time zone,
    updated_at timestamp with time zone,
    _loaded_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: stg_payments; Type: VIEW; Schema: analytics; Owner: -
--

CREATE VIEW analytics.stg_payments AS
 WITH payments AS (
         SELECT payments.payment_id,
            payments.order_id,
            payments.payment_method,
            payments.payment_status,
            payments.amount,
            payments.transaction_ref,
            payments.paid_at,
            payments.created_at,
            payments.updated_at,
            payments._loaded_at
           FROM staging.payments
        ), shared_refs AS (
         SELECT payments.transaction_ref
           FROM payments
          WHERE (payments.transaction_ref IS NOT NULL)
          GROUP BY payments.transaction_ref
         HAVING (count(DISTINCT payments.order_id) > 1)
        )
 SELECT p.payment_id,
    p.order_id,
    lower(NULLIF(TRIM(BOTH FROM p.payment_method), ''::text)) AS payment_method,
    lower(NULLIF(TRIM(BOTH FROM p.payment_status), ''::text)) AS payment_status,
    p.amount,
        CASE
            WHEN (s.transaction_ref IS NULL) THEN NULLIF(TRIM(BOTH FROM p.transaction_ref), ''::text)
            ELSE NULL::text
        END AS transaction_ref,
    (s.transaction_ref IS NOT NULL) AS is_shared_transaction_ref,
    p.paid_at,
    p.created_at,
    p.updated_at,
    p._loaded_at
   FROM (payments p
     LEFT JOIN shared_refs s ON ((p.transaction_ref = s.transaction_ref)));


--
-- Name: int_orders_summary; Type: VIEW; Schema: analytics; Owner: -
--

CREATE VIEW analytics.int_orders_summary AS
 WITH lines AS (
         SELECT stg_order_items.order_id,
            count(*) AS line_count,
            count(*) FILTER (WHERE (NOT stg_order_items.is_invalid_quantity)) AS valid_line_count,
            round(sum((((stg_order_items.quantity)::numeric * stg_order_items.unit_price) * ((1)::numeric - (COALESCE(stg_order_items.discount_pct, (0)::numeric) / (100)::numeric)))), 2) AS lines_total
           FROM analytics.stg_order_items
          GROUP BY stg_order_items.order_id
        ), payments AS (
         SELECT stg_payments.order_id,
            sum(stg_payments.amount) AS amount_paid
           FROM analytics.stg_payments
          WHERE (stg_payments.payment_status = 'successful'::text)
          GROUP BY stg_payments.order_id
        )
 SELECT o.order_id,
    o.customer_id,
    o.order_date,
    o.status,
    o.total_amount,
    COALESCE(l.lines_total, (0)::numeric) AS lines_total,
    (l.order_id IS NULL) AS has_no_items,
    COALESCE(l.valid_line_count, (0)::bigint) AS valid_line_count,
        CASE
            WHEN (abs((o.total_amount - COALESCE(l.lines_total, (0)::numeric))) > 0.05) THEN (o.total_amount - COALESCE(l.lines_total, (0)::numeric))
            ELSE (0)::numeric
        END AS unexplained_amount,
    p.amount_paid,
    (o.total_amount - p.amount_paid) AS payment_shortfall,
    o.is_date_corrected,
    o.is_negative_total
   FROM ((analytics.stg_orders o
     LEFT JOIN lines l ON ((o.order_id = l.order_id)))
     LEFT JOIN payments p ON ((o.order_id = p.order_id)));


--
-- Name: state_regions; Type: TABLE; Schema: analytics; Owner: -
--

CREATE TABLE analytics.state_regions (
    state text,
    region text
);


--
-- Name: addresses; Type: TABLE; Schema: staging; Owner: -
--

CREATE TABLE staging.addresses (
    address_id bigint NOT NULL,
    customer_id bigint,
    address_type text,
    address_line text,
    city text,
    state text,
    country text,
    postal_code text,
    is_default boolean,
    created_at timestamp with time zone,
    updated_at timestamp with time zone,
    _loaded_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: stg_addresses; Type: VIEW; Schema: analytics; Owner: -
--

CREATE VIEW analytics.stg_addresses AS
 SELECT address_id,
    customer_id,
    lower(NULLIF(TRIM(BOTH FROM address_type), ''::text)) AS address_type,
    NULLIF(TRIM(BOTH FROM address_line), ''::text) AS address_line,
    NULLIF(TRIM(BOTH FROM city), ''::text) AS city,
    NULLIF(TRIM(BOTH FROM state), ''::text) AS state,
    NULLIF(TRIM(BOTH FROM country), ''::text) AS country,
    NULLIF(TRIM(BOTH FROM postal_code), ''::text) AS postal_code,
    is_default,
    created_at,
    updated_at,
    _loaded_at
   FROM staging.addresses;


--
-- Name: categories; Type: TABLE; Schema: staging; Owner: -
--

CREATE TABLE staging.categories (
    category_id integer NOT NULL,
    category_name text,
    description text,
    created_at timestamp with time zone,
    updated_at timestamp with time zone,
    _loaded_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: stg_categories; Type: VIEW; Schema: analytics; Owner: -
--

CREATE VIEW analytics.stg_categories AS
 SELECT category_id,
    NULLIF(TRIM(BOTH FROM category_name), ''::text) AS category_name,
    NULLIF(TRIM(BOTH FROM description), ''::text) AS description,
    created_at,
    updated_at,
    _loaded_at
   FROM staging.categories;


--
-- Name: customers; Type: TABLE; Schema: staging; Owner: -
--

CREATE TABLE staging.customers (
    customer_id bigint NOT NULL,
    first_name text,
    last_name text,
    email text,
    phone text,
    signup_date date,
    is_active boolean,
    created_at timestamp with time zone,
    updated_at timestamp with time zone,
    _loaded_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: stg_customers; Type: VIEW; Schema: analytics; Owner: -
--

CREATE VIEW analytics.stg_customers AS
 WITH cleaned AS (
         SELECT customers.customer_id,
            initcap(NULLIF(TRIM(BOTH FROM customers.first_name), ''::text)) AS first_name,
            initcap(NULLIF(TRIM(BOTH FROM customers.last_name), ''::text)) AS last_name,
            lower(NULLIF(TRIM(BOTH FROM customers.email), ''::text)) AS email,
            NULLIF(TRIM(BOTH FROM customers.phone), ''::text) AS phone,
            customers.signup_date,
            customers.is_active,
            customers.created_at,
            customers.updated_at,
            customers._loaded_at
           FROM staging.customers
        )
 SELECT customer_id,
    first_name,
    last_name,
    email,
    phone,
    signup_date,
    is_active,
    created_at,
    updated_at,
    _loaded_at,
        CASE
            WHEN (email IS NULL) THEN customer_id
            ELSE min(customer_id) OVER (PARTITION BY email)
        END AS canonical_customer_id
   FROM cleaned;


--
-- Name: pipeline_run_log; Type: TABLE; Schema: etl; Owner: -
--

CREATE TABLE etl.pipeline_run_log (
    log_id bigint NOT NULL,
    run_id text NOT NULL,
    table_name text NOT NULL,
    load_mode text NOT NULL,
    status text NOT NULL,
    rows_read bigint DEFAULT 0 NOT NULL,
    rows_loaded bigint DEFAULT 0 NOT NULL,
    started_at timestamp with time zone NOT NULL,
    finished_at timestamp with time zone DEFAULT now() NOT NULL,
    error_message text
);


--
-- Name: pipeline_run_log_log_id_seq; Type: SEQUENCE; Schema: etl; Owner: -
--

ALTER TABLE etl.pipeline_run_log ALTER COLUMN log_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME etl.pipeline_run_log_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: schema_changes; Type: TABLE; Schema: etl; Owner: -
--

CREATE TABLE etl.schema_changes (
    change_id bigint NOT NULL,
    table_name text NOT NULL,
    change_type text NOT NULL,
    column_name text,
    old_type text,
    new_type text,
    detected_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: schema_changes_change_id_seq; Type: SEQUENCE; Schema: etl; Owner: -
--

ALTER TABLE etl.schema_changes ALTER COLUMN change_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME etl.schema_changes_change_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: watermarks; Type: TABLE; Schema: etl; Owner: -
--

CREATE TABLE etl.watermarks (
    table_name text NOT NULL,
    last_value timestamp with time zone NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: pipeline_run_log pipeline_run_log_pkey; Type: CONSTRAINT; Schema: etl; Owner: -
--

ALTER TABLE ONLY etl.pipeline_run_log
    ADD CONSTRAINT pipeline_run_log_pkey PRIMARY KEY (log_id);


--
-- Name: schema_changes schema_changes_pkey; Type: CONSTRAINT; Schema: etl; Owner: -
--

ALTER TABLE ONLY etl.schema_changes
    ADD CONSTRAINT schema_changes_pkey PRIMARY KEY (change_id);


--
-- Name: watermarks watermarks_pkey; Type: CONSTRAINT; Schema: etl; Owner: -
--

ALTER TABLE ONLY etl.watermarks
    ADD CONSTRAINT watermarks_pkey PRIMARY KEY (table_name);


--
-- Name: addresses addresses_pkey; Type: CONSTRAINT; Schema: staging; Owner: -
--

ALTER TABLE ONLY staging.addresses
    ADD CONSTRAINT addresses_pkey PRIMARY KEY (address_id);


--
-- Name: categories categories_pkey; Type: CONSTRAINT; Schema: staging; Owner: -
--

ALTER TABLE ONLY staging.categories
    ADD CONSTRAINT categories_pkey PRIMARY KEY (category_id);


--
-- Name: customers customers_pkey; Type: CONSTRAINT; Schema: staging; Owner: -
--

ALTER TABLE ONLY staging.customers
    ADD CONSTRAINT customers_pkey PRIMARY KEY (customer_id);


--
-- Name: order_items order_items_pkey; Type: CONSTRAINT; Schema: staging; Owner: -
--

ALTER TABLE ONLY staging.order_items
    ADD CONSTRAINT order_items_pkey PRIMARY KEY (order_item_id);


--
-- Name: orders orders_pkey; Type: CONSTRAINT; Schema: staging; Owner: -
--

ALTER TABLE ONLY staging.orders
    ADD CONSTRAINT orders_pkey PRIMARY KEY (order_id);


--
-- Name: payments payments_pkey; Type: CONSTRAINT; Schema: staging; Owner: -
--

ALTER TABLE ONLY staging.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (payment_id);


--
-- Name: products products_pkey; Type: CONSTRAINT; Schema: staging; Owner: -
--

ALTER TABLE ONLY staging.products
    ADD CONSTRAINT products_pkey PRIMARY KEY (product_id);


--
-- PostgreSQL database dump complete
--

\unrestrict ESVieqYZiafN9xAv316zW3kL2YfnRe0oEfxNbkStPhdM3UnC7SAzAlRPsLBxyxa

