-- Northstar Retail v1.0
-- PostgreSQL schema for SQL + Python drill environment
-- Analytical history: 2023-01-01 through 2025-12-31
--
-- Design principles:
--   * IDs are generated externally by Python for reproducibility.
--   * Money uses NUMERIC, never floating point.
--   * UTC instants use TIMESTAMPTZ.
--   * Local business timestamps use TIMESTAMP WITHOUT TIME ZONE + timezone column.
--   * Some source/event relationships are intentionally logical only (no FK) so that
--     realistic orphan/late-arrival/data-quality cases can exist.
--   * PostgreSQL ENUMs are intentionally avoided.
--   * Temporal history tables intentionally do not prevent overlapping validity periods.

BEGIN;

CREATE SCHEMA IF NOT EXISTS northstar;
SET search_path TO northstar, public;

-- ============================================================
-- A. LOCATIONS AND ORGANIZATION
-- ============================================================

CREATE TABLE locations (
    location_id        SMALLINT PRIMARY KEY,
    location_code      VARCHAR(12)  NOT NULL UNIQUE,
    location_name      VARCHAR(100) NOT NULL,
    location_type      VARCHAR(12)  NOT NULL,
    city               VARCHAR(80)  NOT NULL,
    voivodeship        VARCHAR(40)  NOT NULL,
    postal_code        VARCHAR(10)  NOT NULL,
    latitude           NUMERIC(9,6) NOT NULL,
    longitude          NUMERIC(9,6) NOT NULL,
    opened_date        DATE         NOT NULL,
    closed_date        DATE,
    active             BOOLEAN      NOT NULL,

    CONSTRAINT chk_locations_type
        CHECK (location_type IN ('store', 'warehouse')),
    CONSTRAINT chk_locations_dates
        CHECK (closed_date IS NULL OR closed_date >= opened_date),
    CONSTRAINT chk_locations_latitude
        CHECK (latitude BETWEEN -90 AND 90),
    CONSTRAINT chk_locations_longitude
        CHECK (longitude BETWEEN -180 AND 180)
);

COMMENT ON TABLE locations IS 'Grain: one physical Northstar location.';

CREATE TABLE stores (
    store_id             SMALLINT PRIMARY KEY,
    location_id          SMALLINT     NOT NULL UNIQUE,
    store_format         VARCHAR(30)  NOT NULL,
    region_code          VARCHAR(20)  NOT NULL,
    sales_area_sqm       INTEGER,
    has_click_collect    BOOLEAN      NOT NULL,
    manager_employee_id  INTEGER,
    store_status         VARCHAR(20)  NOT NULL,

    CONSTRAINT fk_stores_location
        FOREIGN KEY (location_id) REFERENCES locations(location_id),
    CONSTRAINT chk_stores_sales_area
        CHECK (sales_area_sqm IS NULL OR sales_area_sqm > 0),
    CONSTRAINT chk_stores_status
        CHECK (store_status IN ('open', 'temporarily_closed', 'closed'))
    -- manager_employee_id is intentionally a logical FK to employees.
);

COMMENT ON TABLE stores IS 'Grain: one physical retail store. manager_employee_id is intentionally not FK-enforced.';

CREATE TABLE warehouses (
    warehouse_id                   SMALLINT PRIMARY KEY,
    location_id                    SMALLINT     NOT NULL UNIQUE,
    warehouse_code                 VARCHAR(12)  NOT NULL UNIQUE,
    warehouse_type                 VARCHAR(20)  NOT NULL,
    nominal_daily_capacity_orders  INTEGER      NOT NULL,
    service_region                 VARCHAR(50)  NOT NULL,
    warehouse_status               VARCHAR(20)  NOT NULL,

    CONSTRAINT fk_warehouses_location
        FOREIGN KEY (location_id) REFERENCES locations(location_id),
    CONSTRAINT chk_warehouses_type
        CHECK (warehouse_type IN ('central', 'regional')),
    CONSTRAINT chk_warehouses_capacity
        CHECK (nominal_daily_capacity_orders > 0),
    CONSTRAINT chk_warehouses_status
        CHECK (warehouse_status IN ('active', 'restricted', 'closed'))
);

COMMENT ON TABLE warehouses IS 'Grain: one fulfilment warehouse.';

-- ============================================================
-- B. PRODUCT MASTER DATA
-- ============================================================

CREATE TABLE categories (
    category_id         SMALLINT PRIMARY KEY,
    category_code       VARCHAR(20)  NOT NULL UNIQUE,
    category_name       VARCHAR(100) NOT NULL,
    parent_category_id  SMALLINT,
    category_level      SMALLINT     NOT NULL,
    active              BOOLEAN      NOT NULL,

    CONSTRAINT fk_categories_parent
        FOREIGN KEY (parent_category_id) REFERENCES categories(category_id),
    CONSTRAINT chk_categories_level
        CHECK (category_level BETWEEN 1 AND 3),
    CONSTRAINT chk_categories_not_self_parent
        CHECK (parent_category_id IS NULL OR parent_category_id <> category_id)
);

COMMENT ON TABLE categories IS 'Grain: one category hierarchy node.';

CREATE TABLE brands (
    brand_id          INTEGER PRIMARY KEY,
    brand_code        VARCHAR(20)  NOT NULL UNIQUE,
    brand_name        VARCHAR(100) NOT NULL,
    country_code      CHAR(2),
    is_private_label  BOOLEAN      NOT NULL,
    brand_status      VARCHAR(20)  NOT NULL,

    CONSTRAINT chk_brands_status
        CHECK (brand_status IN ('active', 'discontinued'))
);

COMMENT ON TABLE brands IS 'Grain: one product brand.';

CREATE TABLE suppliers (
    supplier_id                 INTEGER PRIMARY KEY,
    supplier_code               VARCHAR(20)  NOT NULL UNIQUE,
    supplier_name               VARCHAR(120) NOT NULL,
    country_code                CHAR(2)      NOT NULL,
    supplier_type               VARCHAR(20)  NOT NULL,
    standard_lead_time_days     SMALLINT     NOT NULL,
    onboarded_date              DATE         NOT NULL,
    offboarded_date             DATE,
    active                      BOOLEAN      NOT NULL,

    CONSTRAINT chk_suppliers_type
        CHECK (supplier_type IN ('domestic', 'eu', 'non_eu')),
    CONSTRAINT chk_suppliers_lead_time
        CHECK (standard_lead_time_days >= 0),
    CONSTRAINT chk_suppliers_dates
        CHECK (offboarded_date IS NULL OR offboarded_date >= onboarded_date)
);

COMMENT ON TABLE suppliers IS 'Grain: one commercial supplier.';

CREATE TABLE products (
    product_id            INTEGER PRIMARY KEY,
    sku                   VARCHAR(32)  NOT NULL UNIQUE,
    product_name          VARCHAR(160) NOT NULL,
    brand_id              INTEGER,
    supplier_id           INTEGER      NOT NULL,
    current_category_id   SMALLINT     NOT NULL,
    launch_date           DATE         NOT NULL,
    discontinued_date     DATE,
    current_list_price    NUMERIC(10,2) NOT NULL,
    standard_cost         NUMERIC(10,2) NOT NULL,
    product_status        VARCHAR(20)   NOT NULL,
    is_private_label      BOOLEAN       NOT NULL,
    weight_kg             NUMERIC(8,3),

    CONSTRAINT fk_products_brand
        FOREIGN KEY (brand_id) REFERENCES brands(brand_id),
    CONSTRAINT fk_products_supplier
        FOREIGN KEY (supplier_id) REFERENCES suppliers(supplier_id),
    CONSTRAINT fk_products_current_category
        FOREIGN KEY (current_category_id) REFERENCES categories(category_id),
    CONSTRAINT chk_products_dates
        CHECK (discontinued_date IS NULL OR discontinued_date >= launch_date),
    CONSTRAINT chk_products_list_price
        CHECK (current_list_price >= 0),
    CONSTRAINT chk_products_standard_cost
        CHECK (standard_cost >= 0),
    CONSTRAINT chk_products_weight
        CHECK (weight_kg IS NULL OR weight_kg > 0),
    CONSTRAINT chk_products_status
        CHECK (product_status IN ('active', 'seasonal', 'discontinued'))
);

COMMENT ON TABLE products IS 'Grain: one SKU. current_category_id/current_list_price represent latest state, not historical state.';

CREATE TABLE product_category_history (
    product_category_history_id  BIGINT PRIMARY KEY,
    product_id                   INTEGER      NOT NULL,
    category_id                  SMALLINT     NOT NULL,
    valid_from                   DATE         NOT NULL,
    valid_to                     DATE,
    assignment_source            VARCHAR(30)  NOT NULL,

    CONSTRAINT fk_product_category_history_product
        FOREIGN KEY (product_id) REFERENCES products(product_id),
    CONSTRAINT fk_product_category_history_category
        FOREIGN KEY (category_id) REFERENCES categories(category_id),
    CONSTRAINT chk_product_category_history_dates
        CHECK (valid_to IS NULL OR valid_to >= valid_from)
    -- Intentionally no exclusion constraint preventing overlapping validity periods.
);

COMMENT ON TABLE product_category_history IS 'Grain: one product-category validity interval. Overlap/gap anomalies are allowed.';

CREATE TABLE product_price_history (
    price_history_id   BIGINT PRIMARY KEY,
    product_id         INTEGER       NOT NULL,
    valid_from         DATE          NOT NULL,
    valid_to           DATE,
    list_price         NUMERIC(10,2) NOT NULL,
    currency_code      CHAR(3)       NOT NULL,
    price_reason       VARCHAR(30)   NOT NULL,
    source_system      VARCHAR(30)   NOT NULL,

    CONSTRAINT fk_product_price_history_product
        FOREIGN KEY (product_id) REFERENCES products(product_id),
    CONSTRAINT chk_product_price_history_dates
        CHECK (valid_to IS NULL OR valid_to >= valid_from),
    CONSTRAINT chk_product_price_history_price
        CHECK (list_price >= 0)
    -- Intentionally no exclusion constraint preventing overlapping validity periods.
);

COMMENT ON TABLE product_price_history IS 'Grain: one product list-price validity interval. Overlap/gap anomalies are allowed.';

-- ============================================================
-- C. CUSTOMERS
-- ============================================================

CREATE TABLE customers (
    customer_id          BIGINT PRIMARY KEY,
    registered_at_utc    TIMESTAMPTZ  NOT NULL,
    signup_channel       VARCHAR(20)  NOT NULL,
    email                VARCHAR(254),
    phone                VARCHAR(40),
    birth_date           DATE,
    home_city            VARCHAR(100),
    home_postal_code     VARCHAR(16),
    loyalty_tier         VARCHAR(20)  NOT NULL,
    marketing_consent    BOOLEAN,
    account_status       VARCHAR(20)  NOT NULL,
    source_system        VARCHAR(30)  NOT NULL,

    CONSTRAINT chk_customers_signup_channel
        CHECK (signup_channel IN ('web', 'android', 'ios', 'store', 'migration')),
    CONSTRAINT chk_customers_loyalty_tier
        CHECK (loyalty_tier IN ('none', 'bronze', 'silver', 'gold')),
    CONSTRAINT chk_customers_status
        CHECK (account_status IN ('active', 'dormant', 'closed'))
    -- email and phone intentionally are not unique.
);

COMMENT ON TABLE customers IS 'Grain: one customer account, not necessarily one real person.';

CREATE TABLE customer_addresses (
    address_id        BIGINT PRIMARY KEY,
    customer_id       BIGINT       NOT NULL,
    address_type      VARCHAR(20)  NOT NULL,
    city              VARCHAR(100) NOT NULL,
    voivodeship       VARCHAR(50),
    postal_code       VARCHAR(16)  NOT NULL,
    country_code      CHAR(2)      NOT NULL,
    valid_from        DATE         NOT NULL,
    valid_to          DATE,
    is_default        BOOLEAN      NOT NULL,
    source_system     VARCHAR(30)  NOT NULL,

    CONSTRAINT fk_customer_addresses_customer
        FOREIGN KEY (customer_id) REFERENCES customers(customer_id),
    CONSTRAINT chk_customer_addresses_type
        CHECK (address_type IN ('home', 'shipping', 'billing')),
    CONSTRAINT chk_customer_addresses_dates
        CHECK (valid_to IS NULL OR valid_to >= valid_from)
);

COMMENT ON TABLE customer_addresses IS 'Grain: one customer address validity version.';

-- ============================================================
-- D. EMPLOYEES
-- ============================================================

CREATE TABLE employees (
    employee_id          INTEGER PRIMARY KEY,
    employee_code        VARCHAR(20)  NOT NULL UNIQUE,
    first_name           VARCHAR(80)  NOT NULL,
    last_name            VARCHAR(100) NOT NULL,
    department           VARCHAR(50)  NOT NULL,
    team_name            VARCHAR(80),
    job_title            VARCHAR(120) NOT NULL,
    manager_employee_id  INTEGER,
    home_location_id     SMALLINT,
    hired_date           DATE         NOT NULL,
    terminated_date      DATE,
    employment_status    VARCHAR(20)  NOT NULL,
    source_system        VARCHAR(30)  NOT NULL,

    CONSTRAINT fk_employees_manager
        FOREIGN KEY (manager_employee_id) REFERENCES employees(employee_id),
    CONSTRAINT fk_employees_home_location
        FOREIGN KEY (home_location_id) REFERENCES locations(location_id),
    CONSTRAINT chk_employees_dates
        CHECK (terminated_date IS NULL OR terminated_date >= hired_date),
    CONSTRAINT chk_employees_not_self_manager
        CHECK (manager_employee_id IS NULL OR manager_employee_id <> employee_id)
);

COMMENT ON TABLE employees IS 'Grain: one employee record. Included primarily for support/store organizational analysis.';

-- ============================================================
-- E. MARKETING AND PROMOTIONS
-- ============================================================

CREATE TABLE campaigns (
    campaign_id        INTEGER PRIMARY KEY,
    campaign_code      VARCHAR(30)  NOT NULL UNIQUE,
    campaign_name      VARCHAR(120) NOT NULL,
    marketing_channel  VARCHAR(30)  NOT NULL,
    objective          VARCHAR(30)  NOT NULL,
    start_date         DATE         NOT NULL,
    end_date           DATE         NOT NULL,
    planned_budget     NUMERIC(12,2) NOT NULL,
    target_segment     VARCHAR(100),
    source_platform    VARCHAR(50),
    campaign_status    VARCHAR(20)  NOT NULL,

    CONSTRAINT chk_campaigns_dates
        CHECK (end_date >= start_date),
    CONSTRAINT chk_campaigns_budget
        CHECK (planned_budget >= 0)
);

COMMENT ON TABLE campaigns IS 'Grain: one marketing campaign.';

CREATE TABLE promotions (
    promotion_id         INTEGER PRIMARY KEY,
    promo_code           VARCHAR(40),
    promotion_name       VARCHAR(120) NOT NULL,
    promotion_type       VARCHAR(30)  NOT NULL,
    promotion_scope      VARCHAR(20)  NOT NULL,
    discount_type        VARCHAR(30)  NOT NULL,
    discount_value       NUMERIC(10,2),
    minimum_order_value  NUMERIC(10,2),
    start_at_local       TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    end_at_local         TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    timezone             VARCHAR(64) NOT NULL,
    stackable            BOOLEAN     NOT NULL,
    max_redemptions      INTEGER,
    eligibility_rules    JSONB,
    promotion_status     VARCHAR(20) NOT NULL,

    CONSTRAINT chk_promotions_dates
        CHECK (end_at_local >= start_at_local),
    CONSTRAINT chk_promotions_discount_value
        CHECK (discount_value IS NULL OR discount_value >= 0),
    CONSTRAINT chk_promotions_minimum_order
        CHECK (minimum_order_value IS NULL OR minimum_order_value >= 0),
    CONSTRAINT chk_promotions_max_redemptions
        CHECK (max_redemptions IS NULL OR max_redemptions > 0)
);

COMMENT ON TABLE promotions IS 'Grain: one commercial promotion definition.';

-- ============================================================
-- F. DIGITAL BEHAVIOUR
-- ============================================================

CREATE TABLE sessions (
    session_id                  BIGINT PRIMARY KEY,
    anonymous_user_id           UUID         NOT NULL,
    customer_id                 BIGINT,
    started_at_utc              TIMESTAMPTZ  NOT NULL,
    ended_at_utc                TIMESTAMPTZ,
    platform                    VARCHAR(12)  NOT NULL,
    device_type                 VARCHAR(20)  NOT NULL,
    os_family                   VARCHAR(30),
    browser_family              VARCHAR(30),
    app_version                 VARCHAR(20),
    traffic_source              VARCHAR(50)  NOT NULL,
    traffic_medium              VARCHAR(50),
    campaign_id                 INTEGER,
    landing_page                VARCHAR(200) NOT NULL,
    country_code                CHAR(2)      NOT NULL,
    is_authenticated_at_start   BOOLEAN      NOT NULL,
    source_system               VARCHAR(30)  NOT NULL,

    CONSTRAINT chk_sessions_platform
        CHECK (platform IN ('web', 'android', 'ios')),
    CONSTRAINT chk_sessions_time_order
        CHECK (ended_at_utc IS NULL OR ended_at_utc >= started_at_utc)
    -- customer_id and campaign_id intentionally are logical FKs only.
);

COMMENT ON TABLE sessions IS 'Grain: one digital session. customer_id/campaign_id are intentionally not FK-enforced.';

CREATE TABLE web_events (
    web_event_row_id   BIGINT PRIMARY KEY,
    source_event_id    UUID         NOT NULL,
    session_id         BIGINT       NOT NULL,
    customer_id        BIGINT,
    event_ts_utc       TIMESTAMPTZ  NOT NULL,
    event_name         VARCHAR(50)  NOT NULL,
    platform           VARCHAR(12)  NOT NULL,
    page_type          VARCHAR(50),
    product_id         INTEGER,
    order_id           BIGINT,
    app_version        VARCHAR(20),
    event_properties   JSONB,
    ingested_at_utc    TIMESTAMPTZ  NOT NULL,
    source_system      VARCHAR(30)  NOT NULL
    -- source_event_id intentionally is not unique.
    -- session_id/customer_id/product_id/order_id intentionally are logical FKs only.
);

COMMENT ON TABLE web_events IS 'Grain: one ingested digital event row, not necessarily one unique real-world event.';

-- ============================================================
-- G. ORDERS
-- ============================================================

CREATE TABLE orders (
    order_id                BIGINT PRIMARY KEY,
    order_number            VARCHAR(30)  NOT NULL UNIQUE,
    customer_id             BIGINT,
    session_id              BIGINT,
    order_channel           VARCHAR(20)  NOT NULL,
    store_id                SMALLINT,
    pickup_store_id         SMALLINT,
    ordered_at_local        TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    order_timezone          VARCHAR(64)  NOT NULL,
    order_status            VARCHAR(30)  NOT NULL,
    delivery_method         VARCHAR(30)  NOT NULL,
    delivery_city           VARCHAR(100),
    delivery_postal_code    VARCHAR(16),
    item_list_amount        NUMERIC(12,2) NOT NULL,
    item_sold_amount        NUMERIC(12,2) NOT NULL,
    order_discount_amount   NUMERIC(12,2) NOT NULL,
    shipping_fee            NUMERIC(10,2) NOT NULL,
    order_total_amount      NUMERIC(12,2) NOT NULL,
    tax_amount              NUMERIC(12,2) NOT NULL,
    currency_code           CHAR(3)       NOT NULL,
    cancelled_at_local      TIMESTAMP WITHOUT TIME ZONE,
    source_system           VARCHAR(30)   NOT NULL,

    CONSTRAINT fk_orders_customer
        FOREIGN KEY (customer_id) REFERENCES customers(customer_id),
    CONSTRAINT fk_orders_store
        FOREIGN KEY (store_id) REFERENCES stores(store_id),
    CONSTRAINT fk_orders_pickup_store
        FOREIGN KEY (pickup_store_id) REFERENCES stores(store_id),
    CONSTRAINT chk_orders_channel
        CHECK (order_channel IN ('store', 'web', 'android', 'ios')),
    CONSTRAINT chk_orders_delivery_method
        CHECK (delivery_method IN ('store_purchase', 'home_delivery', 'parcel_locker', 'click_collect')),
    CONSTRAINT chk_orders_item_list_amount
        CHECK (item_list_amount >= 0),
    CONSTRAINT chk_orders_item_sold_amount
        CHECK (item_sold_amount >= 0),
    CONSTRAINT chk_orders_discount_amount
        CHECK (order_discount_amount >= 0),
    CONSTRAINT chk_orders_shipping_fee
        CHECK (shipping_fee >= 0),
    CONSTRAINT chk_orders_total_amount
        CHECK (order_total_amount >= 0),
    CONSTRAINT chk_orders_tax_amount
        CHECK (tax_amount >= 0)
    -- session_id intentionally is a logical FK only.
    -- No constraint forces cancellation timestamp/status consistency.
);

COMMENT ON TABLE orders IS 'Grain: one commercial order. order_status is the latest snapshot, not full status history.';

CREATE TABLE order_items (
    order_item_id          BIGINT PRIMARY KEY,
    order_id               BIGINT        NOT NULL,
    line_number            SMALLINT      NOT NULL,
    product_id             INTEGER       NOT NULL,
    quantity               SMALLINT      NOT NULL,
    quantity_cancelled     SMALLINT      NOT NULL,
    list_unit_price        NUMERIC(10,2) NOT NULL,
    sold_unit_price        NUMERIC(10,2) NOT NULL,
    item_discount_amount   NUMERIC(12,2) NOT NULL,
    unit_cost              NUMERIC(10,2) NOT NULL,
    tax_amount             NUMERIC(12,2) NOT NULL,
    line_status            VARCHAR(30)   NOT NULL,
    cancelled_at_local     TIMESTAMP WITHOUT TIME ZONE,

    CONSTRAINT uq_order_items_order_line
        UNIQUE (order_id, line_number),
    CONSTRAINT fk_order_items_order
        FOREIGN KEY (order_id) REFERENCES orders(order_id),
    CONSTRAINT fk_order_items_product
        FOREIGN KEY (product_id) REFERENCES products(product_id),
    CONSTRAINT chk_order_items_quantity
        CHECK (quantity > 0),
    CONSTRAINT chk_order_items_quantity_cancelled
        CHECK (quantity_cancelled >= 0),
    CONSTRAINT chk_order_items_list_price
        CHECK (list_unit_price >= 0),
    CONSTRAINT chk_order_items_sold_price
        CHECK (sold_unit_price >= 0),
    CONSTRAINT chk_order_items_discount
        CHECK (item_discount_amount >= 0),
    CONSTRAINT chk_order_items_cost
        CHECK (unit_cost >= 0),
    CONSTRAINT chk_order_items_tax
        CHECK (tax_amount >= 0)
    -- Intentionally no constraint that sold_unit_price <= list_unit_price.
    -- Intentionally no constraint that quantity_cancelled <= quantity.
);

COMMENT ON TABLE order_items IS 'Grain: one SKU line within one order.';

CREATE TABLE order_promotions (
    order_id          BIGINT        NOT NULL,
    promotion_id      INTEGER       NOT NULL,
    entered_code      VARCHAR(40),
    discount_amount   NUMERIC(12,2) NOT NULL,
    applied_at_local  TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    source_system     VARCHAR(30)   NOT NULL,

    CONSTRAINT pk_order_promotions
        PRIMARY KEY (order_id, promotion_id),
    CONSTRAINT fk_order_promotions_order
        FOREIGN KEY (order_id) REFERENCES orders(order_id),
    CONSTRAINT fk_order_promotions_promotion
        FOREIGN KEY (promotion_id) REFERENCES promotions(promotion_id),
    CONSTRAINT chk_order_promotions_discount
        CHECK (discount_amount >= 0)
);

COMMENT ON TABLE order_promotions IS 'Grain: one promotion applied to one order. Order-level discount may include additional non-promotion adjustments.';

-- ============================================================
-- H. PAYMENTS
-- ============================================================

CREATE TABLE payment_attempts (
    payment_attempt_id       BIGINT PRIMARY KEY,
    order_id                 BIGINT        NOT NULL,
    attempt_number           SMALLINT      NOT NULL,
    provider_transaction_id  VARCHAR(80),
    attempted_at_utc         TIMESTAMPTZ   NOT NULL,
    completed_at_utc         TIMESTAMPTZ,
    payment_method           VARCHAR(30)   NOT NULL,
    provider                 VARCHAR(50),
    amount                   NUMERIC(12,2) NOT NULL,
    currency_code            CHAR(3)       NOT NULL,
    status                   VARCHAR(30)   NOT NULL,
    failure_reason           VARCHAR(80),
    three_ds_used            BOOLEAN,
    source_system            VARCHAR(30)   NOT NULL,

    CONSTRAINT uq_payment_attempts_order_attempt
        UNIQUE (order_id, attempt_number),
    CONSTRAINT fk_payment_attempts_order
        FOREIGN KEY (order_id) REFERENCES orders(order_id),
    CONSTRAINT chk_payment_attempts_number
        CHECK (attempt_number > 0),
    CONSTRAINT chk_payment_attempts_amount
        CHECK (amount >= 0),
    CONSTRAINT chk_payment_attempts_time_order
        CHECK (completed_at_utc IS NULL OR completed_at_utc >= attempted_at_utc)
);

COMMENT ON TABLE payment_attempts IS 'Grain: one payment attempt. Attempt success rate and eventual order payment success rate are different metrics.';

-- ============================================================
-- I. FULFILMENT
-- ============================================================

CREATE TABLE shipments (
    shipment_id                 BIGINT PRIMARY KEY,
    order_id                    BIGINT        NOT NULL,
    origin_location_id          SMALLINT      NOT NULL,
    carrier                     VARCHAR(50)   NOT NULL,
    carrier_service_level       VARCHAR(30)   NOT NULL,
    delivery_method             VARCHAR(30)   NOT NULL,
    destination_city            VARCHAR(100),
    destination_postal_code     VARCHAR(16),
    created_at_utc              TIMESTAMPTZ   NOT NULL,
    promised_delivery_date      DATE          NOT NULL,
    shipped_at_utc              TIMESTAMPTZ,
    delivered_at_utc            TIMESTAMPTZ,
    shipment_status             VARCHAR(30)   NOT NULL,
    tracking_number             VARCHAR(80),
    shipping_cost               NUMERIC(10,2) NOT NULL,
    source_system               VARCHAR(30)   NOT NULL,

    CONSTRAINT fk_shipments_order
        FOREIGN KEY (order_id) REFERENCES orders(order_id),
    CONSTRAINT fk_shipments_origin_location
        FOREIGN KEY (origin_location_id) REFERENCES locations(location_id),
    CONSTRAINT chk_shipments_shipping_cost
        CHECK (shipping_cost >= 0)
    -- No constraint forces delivered_at_utc >= shipped_at_utc.
    -- No uniqueness constraint on tracking_number.
);

COMMENT ON TABLE shipments IS 'Grain: one physical shipment. Timing/status inconsistencies may exist as deliberate data-quality cases.';

CREATE TABLE shipment_items (
    shipment_id      BIGINT   NOT NULL,
    order_item_id    BIGINT   NOT NULL,
    quantity_shipped SMALLINT NOT NULL,

    CONSTRAINT pk_shipment_items
        PRIMARY KEY (shipment_id, order_item_id),
    CONSTRAINT fk_shipment_items_shipment
        FOREIGN KEY (shipment_id) REFERENCES shipments(shipment_id),
    CONSTRAINT fk_shipment_items_order_item
        FOREIGN KEY (order_item_id) REFERENCES order_items(order_item_id),
    CONSTRAINT chk_shipment_items_quantity
        CHECK (quantity_shipped > 0)
    -- Cross-row shipped quantity reconciliation is intentionally not DB-enforced.
);

COMMENT ON TABLE shipment_items IS 'Grain: quantity from one order line allocated to one shipment.';

CREATE TABLE shipment_events (
    shipment_event_row_id  BIGINT PRIMARY KEY,
    source_event_id        VARCHAR(100) NOT NULL,
    shipment_id            BIGINT       NOT NULL,
    event_ts_utc           TIMESTAMPTZ  NOT NULL,
    event_type             VARCHAR(50)  NOT NULL,
    raw_status_code        VARCHAR(60),
    location_code          VARCHAR(40),
    source_system          VARCHAR(30)  NOT NULL,
    ingested_at_utc        TIMESTAMPTZ  NOT NULL
    -- source_event_id intentionally is not unique.
    -- shipment_id intentionally is a logical FK only.
);

COMMENT ON TABLE shipment_events IS 'Grain: one ingested logistics event row. Event time and ingestion time are deliberately distinct.';

-- ============================================================
-- J. RETURNS
-- ============================================================

CREATE TABLE returns (
    return_id            BIGINT PRIMARY KEY,
    order_id             BIGINT        NOT NULL,
    customer_id          BIGINT,
    requested_at_local   TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    return_timezone      VARCHAR(64)   NOT NULL,
    received_at_local    TIMESTAMP WITHOUT TIME ZONE,
    processed_at_local   TIMESTAMP WITHOUT TIME ZONE,
    return_channel       VARCHAR(30)   NOT NULL,
    return_status        VARCHAR(30)   NOT NULL,
    refund_amount        NUMERIC(12,2) NOT NULL,
    refund_method        VARCHAR(30),
    source_system        VARCHAR(30)   NOT NULL,

    CONSTRAINT fk_returns_order
        FOREIGN KEY (order_id) REFERENCES orders(order_id),
    CONSTRAINT fk_returns_customer
        FOREIGN KEY (customer_id) REFERENCES customers(customer_id),
    CONSTRAINT chk_returns_refund_amount
        CHECK (refund_amount >= 0)
    -- No chronological constraint is enforced across requested/received/processed timestamps.
);

COMMENT ON TABLE returns IS 'Grain: one return case.';

CREATE TABLE return_items (
    return_item_id       BIGINT PRIMARY KEY,
    return_id            BIGINT        NOT NULL,
    order_item_id        BIGINT        NOT NULL,
    quantity_returned    SMALLINT      NOT NULL,
    reason_code          VARCHAR(40)   NOT NULL,
    item_condition       VARCHAR(30),
    restockable          BOOLEAN,
    refund_amount        NUMERIC(12,2) NOT NULL,
    inspection_notes     TEXT,

    CONSTRAINT uq_return_items_return_order_item
        UNIQUE (return_id, order_item_id),
    CONSTRAINT fk_return_items_return
        FOREIGN KEY (return_id) REFERENCES returns(return_id),
    CONSTRAINT fk_return_items_order_item
        FOREIGN KEY (order_item_id) REFERENCES order_items(order_item_id),
    CONSTRAINT chk_return_items_quantity
        CHECK (quantity_returned > 0),
    CONSTRAINT chk_return_items_refund_amount
        CHECK (refund_amount >= 0)
    -- Cross-row purchased/returned quantity reconciliation is intentionally not DB-enforced.
);

COMMENT ON TABLE return_items IS 'Grain: one returned order item within one return case.';

-- ============================================================
-- K. INVENTORY
-- ============================================================

CREATE TABLE inventory_snapshots (
    inventory_snapshot_row_id  BIGINT PRIMARY KEY,
    source_batch_id            UUID         NOT NULL,
    snapshot_date              DATE         NOT NULL,
    location_id                SMALLINT     NOT NULL,
    product_id                 INTEGER      NOT NULL,
    stock_on_hand              INTEGER      NOT NULL,
    stock_reserved             INTEGER      NOT NULL,
    stock_available            INTEGER      NOT NULL,
    reorder_point              INTEGER      NOT NULL,
    source_system              VARCHAR(30)  NOT NULL,
    ingested_at_utc            TIMESTAMPTZ  NOT NULL,

    CONSTRAINT fk_inventory_snapshots_location
        FOREIGN KEY (location_id) REFERENCES locations(location_id),
    CONSTRAINT chk_inventory_snapshots_reorder_point
        CHECK (reorder_point >= 0)
    -- product_id intentionally is a logical FK only.
    -- Intentionally no uniqueness on (snapshot_date, location_id, product_id).
    -- stock_available is intentionally not constrained to equal on_hand - reserved.
);

COMMENT ON TABLE inventory_snapshots IS 'Physical grain: one ingested snapshot row. Conceptual grain: product x location x business date.';

-- ============================================================
-- L. CUSTOMER SUPPORT
-- ============================================================

CREATE TABLE support_tickets (
    ticket_id                 BIGINT PRIMARY KEY,
    source_ticket_id          VARCHAR(80)  NOT NULL,
    customer_id               BIGINT,
    order_id                  BIGINT,
    created_at_local          TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    first_response_at_local   TIMESTAMP WITHOUT TIME ZONE,
    resolved_at_local         TIMESTAMP WITHOUT TIME ZONE,
    timezone                  VARCHAR(64)  NOT NULL,
    channel                   VARCHAR(30)  NOT NULL,
    category                  VARCHAR(80)  NOT NULL,
    priority                  VARCHAR(20)  NOT NULL,
    status                    VARCHAR(30)  NOT NULL,
    agent_id                  INTEGER,
    csat_score                SMALLINT,
    reopen_count              SMALLINT     NOT NULL,
    subject                   TEXT         NOT NULL,
    source_system             VARCHAR(30)  NOT NULL,

    CONSTRAINT chk_support_tickets_csat
        CHECK (csat_score IS NULL OR csat_score BETWEEN 1 AND 5),
    CONSTRAINT chk_support_tickets_reopen_count
        CHECK (reopen_count >= 0)
    -- customer_id/order_id/agent_id intentionally are logical FKs only.
    -- category intentionally has no controlled-value constraint.
);

COMMENT ON TABLE support_tickets IS 'Grain: one customer-support case. Category values are intentionally imperfect source data.';

-- ============================================================
-- INITIAL INDEX STRATEGY
-- ============================================================

-- Product temporal history
CREATE INDEX idx_product_category_history_product_dates
    ON product_category_history (product_id, valid_from, valid_to);

CREATE INDEX idx_product_price_history_product_dates
    ON product_price_history (product_id, valid_from, valid_to);

-- Customer/address access
CREATE INDEX idx_customer_addresses_customer
    ON customer_addresses (customer_id, valid_from);

CREATE INDEX idx_customers_email
    ON customers (email)
    WHERE email IS NOT NULL;

CREATE INDEX idx_customers_phone
    ON customers (phone)
    WHERE phone IS NOT NULL;

-- Sessions
CREATE INDEX idx_sessions_customer_started
    ON sessions (customer_id, started_at_utc)
    WHERE customer_id IS NOT NULL;

CREATE INDEX idx_sessions_campaign_started
    ON sessions (campaign_id, started_at_utc)
    WHERE campaign_id IS NOT NULL;

CREATE INDEX idx_sessions_started_brin
    ON sessions USING BRIN (started_at_utc);

-- Web events
CREATE INDEX idx_web_events_session_time
    ON web_events (session_id, event_ts_utc);

CREATE INDEX idx_web_events_order
    ON web_events (order_id)
    WHERE order_id IS NOT NULL;

CREATE INDEX idx_web_events_product
    ON web_events (product_id)
    WHERE product_id IS NOT NULL;

CREATE INDEX idx_web_events_event_time_brin
    ON web_events USING BRIN (event_ts_utc);

-- Deliberately no initial GIN index on web_events.event_properties.

-- Orders
CREATE INDEX idx_orders_customer_ordered
    ON orders (customer_id, ordered_at_local)
    WHERE customer_id IS NOT NULL;

CREATE INDEX idx_orders_ordered_at
    ON orders (ordered_at_local);

CREATE INDEX idx_orders_status
    ON orders (order_status);

CREATE INDEX idx_orders_session
    ON orders (session_id)
    WHERE session_id IS NOT NULL;

-- Order items
CREATE INDEX idx_order_items_order
    ON order_items (order_id);

CREATE INDEX idx_order_items_product_order
    ON order_items (product_id, order_id);

-- Promotions
CREATE INDEX idx_order_promotions_promotion
    ON order_promotions (promotion_id, order_id);

-- Payments
CREATE INDEX idx_payment_attempts_provider_time
    ON payment_attempts (provider, attempted_at_utc);

CREATE INDEX idx_payment_attempts_attempted_brin
    ON payment_attempts USING BRIN (attempted_at_utc);

-- Shipments
CREATE INDEX idx_shipments_order
    ON shipments (order_id);

CREATE INDEX idx_shipments_origin_created
    ON shipments (origin_location_id, created_at_utc);

CREATE INDEX idx_shipments_promised_delivery_date
    ON shipments (promised_delivery_date);

-- Shipment items
CREATE INDEX idx_shipment_items_order_item
    ON shipment_items (order_item_id, shipment_id);

-- Shipment events
CREATE INDEX idx_shipment_events_shipment_time
    ON shipment_events (shipment_id, event_ts_utc);

CREATE INDEX idx_shipment_events_event_time_brin
    ON shipment_events USING BRIN (event_ts_utc);

-- Returns
CREATE INDEX idx_returns_order
    ON returns (order_id);

CREATE INDEX idx_returns_customer_requested
    ON returns (customer_id, requested_at_local)
    WHERE customer_id IS NOT NULL;

CREATE INDEX idx_return_items_order_item
    ON return_items (order_item_id);

-- Inventory
CREATE INDEX idx_inventory_location_product_date
    ON inventory_snapshots (location_id, product_id, snapshot_date);

CREATE INDEX idx_inventory_snapshot_date_brin
    ON inventory_snapshots USING BRIN (snapshot_date);

-- Support
CREATE INDEX idx_support_tickets_order
    ON support_tickets (order_id)
    WHERE order_id IS NOT NULL;

CREATE INDEX idx_support_tickets_customer
    ON support_tickets (customer_id)
    WHERE customer_id IS NOT NULL;

CREATE INDEX idx_support_tickets_agent_created
    ON support_tickets (agent_id, created_at_local)
    WHERE agent_id IS NOT NULL;

CREATE INDEX idx_support_tickets_created_brin
    ON support_tickets USING BRIN (created_at_local);

-- Employee hierarchy
CREATE INDEX idx_employees_manager
    ON employees (manager_employee_id)
    WHERE manager_employee_id IS NOT NULL;

COMMIT;
