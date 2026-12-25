-- Exploratory notes. The initial definitions below evolved during the analysis.
-- The final analysis measures cart activity in sessions and monetary leakage from ordered value.
-- Retained value is the amount left after unpaid orders, paid cancellations and refunds.
-- This file contains UPDATE statements. Review individual queries before running them on a working copy.

/*
Stage 0. Define what we're actually trying to answer

Where between customer intent and retained revenue is Northstar losing economic value, why is it happening, and which problems should the business address first?

Establishing definitions:
1) customer intent?
- All ONLINE sessions and associated products that have been added to cart at some point. Just browsing, opening product page isn't considered as high-signal purchase intent. Here I want to narrow down focus from broader low-funnel research behavior to clear intent to commit to a specific SKU and price.
2) potential revenue?
- gross merchandise value (GMV) of all products that have been added to cart (not always led to an order). Potential discounts aren't included.
3) gross sales?
- GMV of finalized transactions
4) successful payment?
- transaction and associated order that eventually was paid, no matter how many payment attempts within a specific order
5) completed sale?
- same as above, but refers to a placed order
6) returned revenue?
- sum of refund amount on item level that were returned later
7) retained revenue?
- not in our scope - I don't have data related to dividents paid to investors
8) revenue leakage?
- culumative Potential Revenue minus Actual Revenue. Can be applicable to specific stages and overall. The metric can be analyzed by timeframe, products, suppliers etc.

*/

/*
Stage 1. Data reconnaissance

Tables involved (funnel leakage related): web_events, sessions, payment_attempts, orders, order_items, shipments, returns, return_items, support_tickets
Additional for leakage investigations: shipment_events, products, promotions, categories, inventory_snapshots, customers, employees
*/
-- ============================================================
-- WEB_EVENTS
-- ============================================================

-- understand the data
SELECT
	*
FROM northstar.web_events
LIMIT 10;

-- check for duplicates
SELECT
	web_event_row_id,
	COUNT(*) AS occurences
FROM northstar.web_events
GROUP BY web_event_row_id
HAVING COUNT(*)>1;
--(no duplicates)

-- datetime range in the table
SELECT
	MIN(event_ts_utc) AS range_start,
	MAX(event_ts_utc) AS range_end
FROM northstar.web_events;
--(years 2023, 2024, 2025)

-- check categorical values for inconsistencies
SELECT
	DISTINCT event_name
FROM northstar.web_events;
--(clean)

SELECT
	DISTINCT platform
FROM northstar.web_events;
--(clean)

SELECT
	DISTINCT page_type
FROM northstar.web_events;

-- investigate NULLs for page_type
SELECT
	*
FROM northstar.web_events
WHERE page_type IS NULL
LIMIT 50;
-- (either session start or session end - expected)

-- ============================================================
-- SESSIONS
-- ============================================================

-- understand the data
SELECT
	*
FROM northstar.sessions
LIMIT 10;

-- check for duplicates
SELECT
	session_id,
	COUNT(*) AS occurences
FROM northstar.sessions
GROUP BY session_id
HAVING COUNT(*)>1;
--(no duplicates)

-- datetime range in the table
SELECT
	MIN(started_at_utc) AS range_start,
	MAX(ended_at_utc) AS range_end
FROM northstar.sessions;
--(years 2023, 2024, 2025)

-- check categorical values for inconsistencies
SELECT
	DISTINCT platform
FROM northstar.sessions;
--(clean)

SELECT
	DISTINCT device_type
FROM northstar.sessions;
--(clean)

SELECT
	DISTINCT os_family
FROM northstar.sessions;
--(clean)

SELECT
	DISTINCT traffic_source
FROM northstar.sessions;
--(clean)

SELECT
	DISTINCT traffic_medium
FROM northstar.sessions;
--(clean)

-- ============================================================
-- PAYMENT_ATTEMPTS
-- ============================================================

-- understand the data
SELECT
	*
FROM northstar.payment_attempts
LIMIT 10;

-- check for duplicates
SELECT
	payment_attempt_id,
	COUNT(*) AS occurences
FROM northstar.payment_attempts
GROUP BY payment_attempt_id
HAVING COUNT(*)>1;
--(no duplicates)

-- datetime range in the table
SELECT
	MIN(attempted_at_utc) AS range_start,
	MAX(attempted_at_utc) AS range_end
FROM northstar.payment_attempts;
--(years 2023, 2024, 2025)

-- check categorical values for inconsistencies
SELECT
	DISTINCT payment_method
FROM northstar.payment_attempts;
--(clean)

SELECT
	DISTINCT status
FROM northstar.payment_attempts;
--(clean)

SELECT
	DISTINCT failure_reason
FROM northstar.payment_attempts;

-- investigate NULLs for failure_reason
SELECT
	*
FROM northstar.payment_attempts
WHERE failure_reason IS NULL
LIMIT 50;
-- (not applicable for succeded transactions - expected)

SELECT
	DISTINCT provider
FROM northstar.payment_attempts;

-- investigate NULLs for provider
SELECT
	*
FROM northstar.payment_attempts
WHERE provider IS NULL
LIMIT 50;
-- (NULLs when paid by cash in a physical store - expected and not applicable for the analysis)

-- check monetary fields
SELECT
	MIN(amount) AS min_amount,
	MAX(amount) AS max_amount
FROM northstar.payment_attempts;
-- (4.24	43228.14)

SELECT
	*
FROM northstar.payment_attempts
WHERE amount IS NULL;
-- (0 rows returned)
-- (means all fine)

-- ============================================================
-- ORDERS
-- ============================================================

-- understand the data
SELECT *
FROM northstar.orders
LIMIT 10;

-- check for duplicates
SELECT
	order_id,
	COUNT(*) AS occurences
FROM northstar.orders
GROUP BY order_id
HAVING COUNT(*)>1;
--(no duplicates)

-- datetime range in the table
SELECT
	MIN(ordered_at_local) AS range_start,
	MAX(ordered_at_local) AS range_end
FROM northstar.orders;
--(years 2023, 2024, 2025)

-- check categorical values for inconsistencies
SELECT
	DISTINCT order_channel
FROM northstar.orders;
--(clean)

-- check categorical values for inconsistencies
SELECT
	DISTINCT order_status
FROM northstar.orders;
--(clean)

-- check categorical values for inconsistencies
SELECT
	DISTINCT delivery_method
FROM northstar.orders;
--(clean)

-- check categorical values for inconsistencies
SELECT
	DISTINCT delivery_city
FROM northstar.orders;
--(capitalized and mixed versions identified)

-- clean delivery_city column
UPDATE northstar.orders
	SET delivery_city = INITCAP(delivery_city);

UPDATE northstar.orders
	SET delivery_city = 'Gdańsk'
	WHERE delivery_city = 'Gdansk';

UPDATE northstar.orders
	SET delivery_city = 'Kraków'
	WHERE delivery_city = 'Krakow';

UPDATE northstar.orders
	SET delivery_city = 'Łódź'
	WHERE delivery_city = 'Lodz';

UPDATE northstar.orders
	SET delivery_city = 'Poznań'
	WHERE delivery_city = 'Poznan';

UPDATE northstar.orders
	SET delivery_city = 'Warszawa'
	WHERE delivery_city = 'Warsaw';

UPDATE northstar.orders
	SET delivery_city = 'Wrocław'
	WHERE delivery_city = 'Wroclaw';
-- (reduced to 20 unique values + NULLS where delivery not applicable)

SELECT *
FROM northstar.orders
WHERE delivery_city IS NULL;
-- (confirmed that delivery_city NULLs happen only for in-store purchases)


-- check monetary fields
SELECT
	MIN(item_list_amount) AS min_amount,
	MAX(item_list_amount) AS max_amount
FROM northstar.orders;
-- (4.99	43239.99)

SELECT
	*
FROM northstar.orders
WHERE item_list_amount IS NULL;
-- (0 rows returned)
-- (means all fine)

-- check monetary fields
SELECT
	MIN(item_sold_amount) AS min_amount,
	MAX(item_sold_amount) AS max_amount
FROM northstar.orders;
-- (4.24	43228.14)

SELECT
	*
FROM northstar.orders
WHERE item_sold_amount IS NULL;
-- (0 rows returned)
-- (means all fine)

-- check monetary fields
SELECT
	MIN(order_discount_amount) AS min_amount,
	MAX(order_discount_amount) AS max_amount
FROM northstar.orders;
-- (0.00	9194.84)

SELECT
	*
FROM northstar.orders
WHERE order_discount_amount IS NULL;
-- (0 rows returned)
-- (means all fine)

-- check monetary fields
SELECT
	MIN(shipping_fee) AS min_amount,
	MAX(shipping_fee) AS max_amount
FROM northstar.orders;
-- (0.00	14.99)

SELECT
	*
FROM northstar.orders
WHERE shipping_fee IS NULL;
-- (0 rows returned)
-- (means all fine)

-- check monetary fields
SELECT
	MIN(order_total_amount) AS min_amount,
	MAX(order_total_amount) AS max_amount
FROM northstar.orders;
-- (4.24	43228.14)

SELECT
	*
FROM northstar.orders
WHERE order_total_amount IS NULL;
-- (0 rows returned)
-- (means all fine)

-- check monetary fields
SELECT
	MIN(tax_amount) AS min_amount,
	MAX(tax_amount) AS max_amount
FROM northstar.orders;
-- (0.79	8083.31)

SELECT
	*
FROM northstar.orders
WHERE tax_amount IS NULL;
-- (0 rows returned)
-- (means all fine)

-- ============================================================
-- ORDER_ITEMS
-- ============================================================

-- understand the data
SELECT *
FROM northstar.order_items
LIMIT 10;

-- check for duplicates
SELECT
    order_item_id,
    COUNT(*) AS occurences
FROM northstar.order_items
GROUP BY order_item_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- check for duplicate order-line combinations
SELECT
    order_id,
    line_number,
    COUNT(*) AS occurences
FROM northstar.order_items
GROUP BY
    order_id,
    line_number
HAVING COUNT(*) > 1;
-- (no duplicates)

-- check categorical values for inconsistencies
SELECT
    DISTINCT line_status
FROM northstar.order_items;
-- (clean)

-- check quantity fields
SELECT
    MIN(quantity) AS min_quantity,
    MAX(quantity) AS max_quantity,
    MIN(quantity_cancelled) AS min_quantity_cancelled,
    MAX(quantity_cancelled) AS max_quantity_cancelled
FROM northstar.order_items;
-- (makes sense)

-- sanity-check cancellation quantities
SELECT *
FROM northstar.order_items
WHERE quantity_cancelled > quantity;
-- (no such cases)

-- investigate cancelled timestamp
SELECT *
FROM northstar.order_items
WHERE cancelled_at_local IS NOT NULL
LIMIT 50;
-- (makes sense - only cancelled, partially cancelled item_lines)

-- check monetary fields
SELECT
    MIN(list_unit_price) AS min_list_unit_price,
    MAX(list_unit_price) AS max_list_unit_price,
    MIN(sold_unit_price) AS min_sold_unit_price,
    MAX(sold_unit_price) AS max_sold_unit_price,
    MIN(item_discount_amount) AS min_item_discount_amount,
    MAX(item_discount_amount) AS max_item_discount_amount,
    MIN(unit_cost) AS min_unit_cost,
    MAX(unit_cost) AS max_unit_cost,
    MIN(tax_amount) AS min_tax_amount,
    MAX(tax_amount) AS max_tax_amount
FROM northstar.order_items;
-- (clean)

-- check NULLs in monetary fields
SELECT *
FROM northstar.order_items
WHERE list_unit_price IS NULL
   OR sold_unit_price IS NULL
   OR item_discount_amount IS NULL
   OR unit_cost IS NULL
   OR tax_amount IS NULL;
-- (0 rows - all fine)

-- sanity-check sold price vs list price
SELECT *
FROM northstar.order_items
WHERE sold_unit_price > list_unit_price
LIMIT 50;
-- (0 rows)



-- ============================================================
-- SHIPMENTS
-- ============================================================

-- understand the data
SELECT *
FROM northstar.shipments
LIMIT 10;

-- check for duplicates
SELECT
    shipment_id,
    COUNT(*) AS occurences
FROM northstar.shipments
GROUP BY shipment_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- datetime range in the table
SELECT
    MIN(created_at_utc) AS created_range_start,
    MAX(created_at_utc) AS created_range_end,
    MIN(promised_delivery_date) AS promised_range_start,
    MAX(promised_delivery_date) AS promised_range_end,
    MIN(shipped_at_utc) AS shipped_range_start,
    MAX(shipped_at_utc) AS shipped_range_end,
    MIN(delivered_at_utc) AS delivered_range_start,
    MAX(delivered_at_utc) AS delivered_range_end
FROM northstar.shipments;
-- (years 2023 through 2025, with some orders delivered up to 2026-01-09)

-- check categorical values for inconsistencies
SELECT
    DISTINCT carrier
FROM northstar.shipments;
-- (clean)

SELECT
    DISTINCT carrier_service_level
FROM northstar.shipments;
-- (clean)

SELECT
    DISTINCT delivery_method
FROM northstar.shipments;
-- (clean)

SELECT
    DISTINCT shipment_status
FROM northstar.shipments;
-- (clean: either collected or delivered)

-- investigate destination NULLs
SELECT *
FROM northstar.shipments
WHERE destination_city IS NULL
   OR destination_postal_code IS NULL
LIMIT 50;
-- (no missing values)

-- investigate timestamp NULLs
SELECT *
FROM northstar.shipments
WHERE shipped_at_utc IS NULL
   OR delivered_at_utc IS NULL
LIMIT 50;
-- (0 rows)

-- sanity-check chronology
SELECT *
FROM northstar.shipments
WHERE shipped_at_utc < created_at_utc
   OR delivered_at_utc < shipped_at_utc
LIMIT 50;
-- (no such records)

-- check monetary fields
SELECT
    MIN(shipping_cost) AS min_shipping_cost,
    MAX(shipping_cost) AS max_shipping_cost
FROM northstar.shipments;
-- (makes sense)

SELECT *
FROM northstar.shipments
WHERE shipping_cost IS NULL;
-- (no nulls - all fine)



-- ============================================================
-- RETURNS
-- ============================================================

-- understand the data
SELECT *
FROM northstar.returns
LIMIT 10;

-- check for duplicates
SELECT
    return_id,
    COUNT(*) AS occurences
FROM northstar.returns
GROUP BY return_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- datetime range in the table
SELECT
    MIN(requested_at_local) AS requested_range_start,
    MAX(requested_at_local) AS requested_range_end,
    MIN(received_at_local) AS received_range_start,
    MAX(received_at_local) AS received_range_end,
    MIN(processed_at_local) AS processed_range_start,
    MAX(processed_at_local) AS processed_range_end
FROM northstar.returns;
-- (01-2023 through 02-2026)

-- check categorical values for inconsistencies
SELECT
    DISTINCT return_channel
FROM northstar.returns;
-- (clean)

SELECT
    DISTINCT return_status
FROM northstar.returns;
-- (clean)

SELECT
    DISTINCT refund_method
FROM northstar.returns;
-- (some null values besides 4 distinct values)

-- investigate NULL refund methods
SELECT *
FROM northstar.returns
WHERE refund_method IS NULL
LIMIT 50;
-- (records where refund amount is 0 - makes sense)

-- investigate NULL customer IDs
SELECT *
FROM northstar.returns
WHERE customer_id IS NULL
LIMIT 50;
-- (likely guests - not registered customers)

-- sanity-check chronology
SELECT *
FROM northstar.returns
WHERE received_at_local < requested_at_local
   OR processed_at_local < requested_at_local
   OR processed_at_local < received_at_local
LIMIT 50;
-- (no such cases)

-- check monetary fields
SELECT
    MIN(refund_amount) AS min_refund_amount,
    MAX(refund_amount) AS max_refund_amount
FROM northstar.returns;
-- (0.00	24663.00)

SELECT *
FROM northstar.returns
WHERE refund_amount IS NULL;
-- (no nulls)



-- ============================================================
-- RETURN_ITEMS
-- ============================================================

-- understand the data
SELECT *
FROM northstar.return_items
LIMIT 10;

-- check for duplicates
SELECT
    return_item_id,
    COUNT(*) AS occurences
FROM northstar.return_items
GROUP BY return_item_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- check for duplicate return-item combinations
SELECT
    return_id,
    order_item_id,
    COUNT(*) AS occurences
FROM northstar.return_items
GROUP BY
    return_id,
    order_item_id
HAVING COUNT(*) > 1;
-- (no return-item duplicates)

-- check categorical values for inconsistencies
SELECT
    DISTINCT reason_code
FROM northstar.return_items;
-- (clean)

SELECT
    DISTINCT item_condition
FROM northstar.return_items;
-- (clean)

SELECT
    DISTINCT restockable
FROM northstar.return_items;
-- (true / false)

-- investigate NULL item condition
SELECT *
FROM northstar.return_items
WHERE item_condition IS NULL
LIMIT 50;
-- (no such records - fine)

-- investigate NULL restockable status
SELECT *
FROM northstar.return_items
WHERE restockable IS NULL
LIMIT 50;
-- (no such records - fine)

-- check quantity fields
SELECT
    MIN(quantity_returned) AS min_quantity_returned,
    MAX(quantity_returned) AS max_quantity_returned
FROM northstar.return_items;
-- (1	4)

-- check monetary fields
SELECT
    MIN(refund_amount) AS min_refund_amount,
    MAX(refund_amount) AS max_refund_amount
FROM northstar.return_items;
-- (0.00	17787.00)

SELECT *
FROM northstar.return_items
WHERE refund_amount IS NULL;
-- (no nulls)



-- ============================================================
-- SUPPORT_TICKETS
-- ============================================================

-- understand the data
SELECT *
FROM northstar.support_tickets
LIMIT 10;

-- check for duplicates
SELECT
    ticket_id,
    COUNT(*) AS occurences
FROM northstar.support_tickets
GROUP BY ticket_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- check source ticket IDs for repeated source records
SELECT
    source_ticket_id,
    COUNT(*) AS occurences
FROM northstar.support_tickets
GROUP BY source_ticket_id
HAVING COUNT(*) > 1
ORDER BY occurences DESC;
-- (no duplicates)

-- datetime range in the table
SELECT
    MIN(created_at_local) AS created_range_start,
    MAX(created_at_local) AS created_range_end,
    MIN(first_response_at_local) AS response_range_start,
    MAX(first_response_at_local) AS response_range_end,
    MIN(resolved_at_local) AS resolved_range_start,
    MAX(resolved_at_local) AS resolved_range_end
FROM northstar.support_tickets;
-- (01-2023 until early 02-2026)

-- check categorical values for inconsistencies
SELECT
    DISTINCT channel
FROM northstar.support_tickets;
-- (clean)

SELECT
    DISTINCT category
FROM northstar.support_tickets
ORDER BY category;
-- (inconsistent values featuring uppercase, lowercase, hyphens, underscores etc)

-- clean category column
-- established baseline: lowercase with underscore between words
UPDATE northstar.support_tickets
	SET category = LOWER(category);

UPDATE northstar.support_tickets
	SET category = REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(category, '-', '_'), '&', '_'), '/', '_'), ' ', '_'), '___', '_');

/* after initial cleaning
"account_access"
"cancel_order"
"cancellation"
"cancellation_case"
"change_order"
"click_collect"
"delivery_delay"
"delivery_exception"
"delivery_problem"
"late_delivery"
"login_account"
"loyalty"
"loyalty_program"
"order_change"
"order_status"
"payment_issue"
"payment_problem"
"product_defect"
"product_info"
"product_information"
"product_quality"
"return_refund"
"returns_refunds"
"warranty"
"warranty_policy"
"where_is_my_order"
*/

SELECT *
FROM northstar.support_tickets
WHERE category = 'where_is_my_order';
-- (substantially the same case as order_status)

SELECT *
FROM northstar.support_tickets
WHERE category = 'warranty' 
	OR category = 'warranty_policy'; --more common
-- (substantially the same)

SELECT *
FROM northstar.support_tickets
WHERE category = 'return_refund' --more common
	OR category = 'returns_refunds';
-- (substantially the same)

SELECT *
FROM northstar.support_tickets
WHERE category = 'product_information' --more common
	OR category = 'product_info';
-- (substantially the same)

SELECT *
FROM northstar.support_tickets
WHERE category = 'product_defect' 
	OR category = 'product_quality'; --more common
-- (substantially the same)

SELECT *
FROM northstar.support_tickets
WHERE category = 'payment_problem' 
	OR category = 'payment_issue'; --more common
-- (substantially the same)

SELECT *
FROM northstar.support_tickets
WHERE category = 'change_order' 
	OR category = 'order_change'; --more common
-- (substantially the same)

SELECT *
FROM northstar.support_tickets
WHERE category = 'loyalty' 
	OR category = 'loyalty_program'; --more common
-- (substantially the same)

SELECT *
FROM northstar.support_tickets
WHERE category = 'login_account' 
	OR category = 'account_access'; --more common
-- (substantially the same)

SELECT *
FROM northstar.support_tickets
WHERE category = 'late_delivery' 
	OR category = 'delivery_delay'; --more common
-- (substantially the same)

SELECT *
FROM northstar.support_tickets
WHERE category = 'delivery_exception' --more common
	OR category = 'delivery_problem'; 
-- (substantially the same)

SELECT *
FROM northstar.support_tickets
WHERE category = 'cancellation_case' 
	OR category = 'cancellation' --more common
	OR category = 'cancel_order'; 
-- (substantially the same)

-- standardize category cases
UPDATE northstar.support_tickets
	SET category = 'order_status'
	WHERE category = 'where_is_my_order'

UPDATE northstar.support_tickets
	SET category = 'warranty_policy'
	WHERE category = 'warranty';

UPDATE northstar.support_tickets
	SET category = 'return_refund'
	WHERE category = 'returns_refunds';

UPDATE northstar.support_tickets
	SET category = 'product_information'
	WHERE category = 'product_info';

UPDATE northstar.support_tickets
	SET category = 'product_quality'
	WHERE category = 'product_defect';

UPDATE northstar.support_tickets
	SET category = 'payment_issue'
	WHERE category = 'payment_problem';

UPDATE northstar.support_tickets
	SET category = 'order_change'
	WHERE category = 'change_order';

UPDATE northstar.support_tickets
	SET category = 'loyalty_program'
	WHERE category = 'loyalty';

UPDATE northstar.support_tickets
	SET category = 'account_access'
	WHERE category = 'login_account';

UPDATE northstar.support_tickets
	SET category = 'delivery_delay'
	WHERE category = 'late_delivery';

UPDATE northstar.support_tickets
	SET category = 'delivery_exception'
	WHERE category = 'delivery_problem';

UPDATE northstar.support_tickets
	SET category = 'cancellation'
	WHERE category = 'cancellation_case'
		OR category = 'cancel_order';

/* FINAL DISTINCT category values
"account_access"
"cancellation"
"click_collect"
"delivery_delay"
"delivery_exception"
"loyalty_program"
"order_change"
"order_status"
"payment_issue"
"product_information"
"product_quality"
"return_refund"
"warranty_policy"
*/


SELECT
    DISTINCT priority
FROM northstar.support_tickets;
-- (clean)

SELECT
    DISTINCT status
FROM northstar.support_tickets;
-- (clean)

-- investigate NULL order IDs
SELECT *
FROM northstar.support_tickets
WHERE order_id IS NULL
LIMIT 50;
-- (either warranty_policy, product_information, or loyalty_program requests - not tied to a specific order)

-- investigate NULL customer IDs
SELECT *
FROM northstar.support_tickets
WHERE customer_id IS NULL
LIMIT 50;
-- (presumabely not registered guests)

-- investigate NULL agent IDs
SELECT *
FROM northstar.support_tickets
WHERE agent_id IS NULL
LIMIT 50;
-- (response and resolve timestamps are also NULL - technically makes sense - requests never answered - worth investigating)

-- investigate NULL CSAT scores
SELECT *
FROM northstar.support_tickets
WHERE csat_score IS NULL
LIMIT 50;
-- (customers didn't rate - it's okay)

-- check CSAT and reopen ranges
SELECT
    MIN(csat_score) AS min_csat,
    MAX(csat_score) AS max_csat,
    MIN(reopen_count) AS min_reopen_count,
    MAX(reopen_count) AS max_reopen_count
FROM northstar.support_tickets;
-- (makes sense)

-- sanity-check chronology
SELECT *
FROM northstar.support_tickets
WHERE first_response_at_local < created_at_local
   OR resolved_at_local < created_at_local
   OR resolved_at_local < first_response_at_local
LIMIT 50;
-- (no such cases)



-- ============================================================
-- SHIPMENT_EVENTS
-- ============================================================

-- understand the data
SELECT *
FROM northstar.shipment_events
LIMIT 10;

-- check for duplicates
SELECT
    shipment_event_row_id,
    COUNT(*) AS occurences
FROM northstar.shipment_events
GROUP BY shipment_event_row_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- investigate repeated source event IDs
SELECT
    source_event_id,
    COUNT(*) AS occurences
FROM northstar.shipment_events
GROUP BY source_event_id
HAVING COUNT(*) > 1
ORDER BY occurences DESC;
-- (no duplicates)

-- datetime range in the table
SELECT
    MIN(event_ts_utc) AS event_range_start,
    MAX(event_ts_utc) AS event_range_end,
    MIN(ingested_at_utc) AS ingestion_range_start,
    MAX(ingested_at_utc) AS ingestion_range_end
FROM northstar.shipment_events;
-- (from 2023-01-01 to 2026-01-09)

-- check categorical values for inconsistencies
SELECT
    DISTINCT event_type
FROM northstar.shipment_events;
-- (clean)

SELECT
    DISTINCT raw_status_code
FROM northstar.shipment_events
ORDER BY raw_status_code;
-- (clean)

SELECT
    DISTINCT location_code
FROM northstar.shipment_events
ORDER BY location_code;
-- (some post codes are entered as xxxxx instead of xx-xxx; not critical for now)

SELECT
    DISTINCT source_system
FROM northstar.shipment_events;
-- (clean)

-- investigate NULL raw status codes
SELECT *
FROM northstar.shipment_events
WHERE raw_status_code IS NULL
LIMIT 50;
-- (no such cases)

-- investigate NULL location codes
SELECT *
FROM northstar.shipment_events
WHERE location_code IS NULL
LIMIT 50;
-- (no such cases)

-- sanity-check ingestion timestamp
SELECT *
FROM northstar.shipment_events
WHERE ingested_at_utc < event_ts_utc
LIMIT 50;
-- (no such cases)



-- ============================================================
-- PRODUCTS
-- ============================================================

-- understand the data
SELECT *
FROM northstar.products
LIMIT 10;

-- check for duplicates
SELECT
    product_id,
    COUNT(*) AS occurences
FROM northstar.products
GROUP BY product_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- check SKU uniqueness
SELECT
    sku,
    COUNT(*) AS occurences
FROM northstar.products
GROUP BY sku
HAVING COUNT(*) > 1;
-- (all SKUs are unique)

-- date range in the table
SELECT
    MIN(launch_date) AS launch_range_start,
    MAX(launch_date) AS launch_range_end,
    MIN(discontinued_date) AS discontinued_range_start,
    MAX(discontinued_date) AS discontinued_range_end
FROM northstar.products;
-- (launch range - 2018-2025; discontinued range - late 2018-2025)

-- check categorical values for inconsistencies
SELECT
    DISTINCT product_status
FROM northstar.products;
-- (clean)

SELECT
    DISTINCT is_private_label
FROM northstar.products;
-- (false true)

-- investigate NULL brand IDs
SELECT *
FROM northstar.products
WHERE brand_id IS NULL
LIMIT 50;
-- (no such records)

-- check monetary fields
SELECT
    MIN(current_list_price) AS min_list_price,
    MAX(current_list_price) AS max_list_price,
    MIN(standard_cost) AS min_standard_cost,
    MAX(standard_cost) AS max_standard_cost
FROM northstar.products;
-- (clean)

SELECT *
FROM northstar.products
WHERE current_list_price IS NULL
   OR standard_cost IS NULL;
-- (no nulls)

-- sanity-check products where standard cost exceeds current list price
SELECT *
FROM northstar.products
WHERE standard_cost > current_list_price
LIMIT 50;
-- (no such records)

-- check weight field
SELECT
    MIN(weight_kg) AS min_weight,
    MAX(weight_kg) AS max_weight
FROM northstar.products;
-- (makes sense)

SELECT *
FROM northstar.products
WHERE weight_kg IS NULL
LIMIT 50;
-- (no missing weight records)



-- ============================================================
-- PRODUCT_PRICE_HISTORY
-- ============================================================

-- understand the data
SELECT *
FROM northstar.product_price_history
LIMIT 10;

-- check for duplicates
SELECT
	price_history_id,
	COUNT(*) AS occurences
FROM northstar.product_price_history
GROUP BY price_history_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- check date ranges
SELECT
	MIN(valid_from) AS min_start_date,
	MAX(valid_from) AS max_start_date,
	MIN(valid_to) AS min_end_date,
	MAX(valid_to) AS max_end_date
FROM northstar.product_price_history;
-- (makes sense)

-- check for nulls in date columns
SELECT *
FROM northstar.product_price_history
WHERE valid_from IS NULL;
-- (no such records)

SELECT *
FROM northstar.product_price_history
WHERE valid_to IS NULL;
-- (when it's the last known price)

-- check the monetary field
SELECT 
	MIN(list_price) AS min_price,
	MAX(list_price) AS max_price
FROM northstar.product_price_history;
-- (4.99	8049.00)

SELECT *
FROM northstar.product_price_history
WHERE list_price IS NULL;
-- (no such cases)

-- check categorical values for consistency
SELECT
	DISTINCT price_reason
FROM northstar.product_price_history;
-- (clean)

SELECT
	DISTINCT source_system consistent
FROM northstar.product_price_history;
-- (clean)



-- ============================================================
-- PROMOTIONS
-- ============================================================

-- understand the data
SELECT *
FROM northstar.promotions
LIMIT 10;

-- check for duplicates
SELECT
    promotion_id,
    COUNT(*) AS occurences
FROM northstar.promotions
GROUP BY promotion_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- datetime range in the table
SELECT
    MIN(start_at_local) AS range_start,
    MAX(end_at_local) AS range_end
FROM northstar.promotions;
-- (from 2023-01-04 until 2025-12-31)

-- check categorical values for inconsistencies
SELECT
    DISTINCT promotion_type
FROM northstar.promotions;
-- (clean)

SELECT
    DISTINCT promotion_scope
FROM northstar.promotions;
-- (clean)

SELECT
    DISTINCT discount_type
FROM northstar.promotions;
-- (clean)

SELECT
    DISTINCT stackable
FROM northstar.promotions;
-- (binary: true false)

SELECT
    DISTINCT promotion_status
FROM northstar.promotions;
-- (only one value: 'completed')

-- investigate NULL promo codes
SELECT *
FROM northstar.promotions
WHERE promo_code IS NULL
LIMIT 50;
-- (it's okay - central promotions that didn't require a customer to provide a promo_code)

-- investigate NULL discount values
SELECT *
FROM northstar.promotions
WHERE discount_value IS NULL
LIMIT 50;
-- (free_shipping)

-- investigate NULL minimum order values
SELECT *
FROM northstar.promotions
WHERE minimum_order_value IS NULL
LIMIT 50;
-- (these promos were applicable regardless of order amount)

-- investigate NULL maximum redemptions
SELECT *
FROM northstar.promotions
WHERE max_redemptions IS NULL
LIMIT 50;
-- (makes sense)

-- check monetary fields
SELECT
    MIN(discount_value) AS min_discount_value,
    MAX(discount_value) AS max_discount_value,
    MIN(minimum_order_value) AS min_order_value,
    MAX(minimum_order_value) AS max_order_value
FROM northstar.promotions;
-- (clean)

-- check redemption limits
SELECT
    MIN(max_redemptions) AS min_max_redemptions,
    MAX(max_redemptions) AS max_max_redemptions
FROM northstar.promotions;
-- (clean)



-- ============================================================
-- CATEGORIES
-- ============================================================

-- understand the data
SELECT *
FROM northstar.categories
LIMIT 10;

-- check for duplicates
SELECT
    category_id,
    COUNT(*) AS occurences
FROM northstar.categories
GROUP BY category_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- check category code uniqueness
SELECT
    category_code,
    COUNT(*) AS occurences
FROM northstar.categories
GROUP BY category_code
HAVING COUNT(*) > 1;
-- (no duplicates)

-- check categorical values for inconsistencies
SELECT
    DISTINCT category_level
FROM northstar.categories
ORDER BY category_level;
-- (either 1, 2 or 3)

SELECT
    DISTINCT active
FROM northstar.categories;
-- (all values are True)

-- investigate parent categories
SELECT *
FROM northstar.categories
WHERE parent_category_id IS NULL;
-- (no parent category for 8 category_names - not applicable)

-- sanity-check hierarchy by level
SELECT
    category_level,
    COUNT(*) AS categories,
    COUNT(*) FILTER (WHERE parent_category_id IS NULL) AS without_parent,
    COUNT(*) FILTER (WHERE parent_category_id IS NOT NULL) AS with_parent
FROM northstar.categories
GROUP BY category_level
ORDER BY category_level;
-- (8 level-1 categories don't have parent - makes sense)



-- ============================================================
-- INVENTORY_SNAPSHOTS
-- ============================================================

-- understand the data
SELECT *
FROM northstar.inventory_snapshots
LIMIT 10;

-- check for physical row duplicates
SELECT
    inventory_snapshot_row_id,
    COUNT(*) AS occurences
FROM northstar.inventory_snapshots
GROUP BY inventory_snapshot_row_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- check for multiple physical rows at the conceptual grain
SELECT
    snapshot_date,
    location_id,
    product_id,
    COUNT(*) AS occurences
FROM northstar.inventory_snapshots
GROUP BY
    snapshot_date,
    location_id,
    product_id
HAVING COUNT(*) > 1
ORDER BY occurences DESC;
-- (6750 occurences of the same date x location x product_id)

-- investigate a couple of such duplicate occurences
SELECT
	*
FROM northstar.inventory_snapshots
WHERE (snapshot_date = '2023-01-15'
	AND location_id = 1
	AND product_id = 51)
	OR (snapshot_date = '2023-03-23'
	AND location_id = 1
	AND product_id = 234)
	OR (snapshot_date = '2023-07-18'
	AND location_id = 1
	AND product_id = 116)
ORDER BY snapshot_date;
-- (Something to be aware of: the differences ranging seconds to several minutes; likely source system glitches but I wouldn't deduplicate on this grain since it's possible to place an order between two measurements)

-- date range in the table
SELECT
    MIN(snapshot_date) AS range_start,
    MAX(snapshot_date) AS range_end
FROM northstar.inventory_snapshots;
-- ("2023-01-01"	"2025-12-31")

-- check source systems
SELECT
    DISTINCT source_system
FROM northstar.inventory_snapshots;
-- (the only value is 'inventory_erp')

-- check stock fields
SELECT
    MIN(stock_on_hand) AS min_stock_on_hand,
    MAX(stock_on_hand) AS max_stock_on_hand,
    MIN(stock_reserved) AS min_stock_reserved,
    MAX(stock_reserved) AS max_stock_reserved,
    MIN(stock_available) AS min_stock_available,
    MAX(stock_available) AS max_stock_available,
    MIN(reorder_point) AS min_reorder_point,
    MAX(reorder_point) AS max_reorder_point
FROM northstar.inventory_snapshots;
-- (all makes sense)

-- investigate negative stock values
SELECT *
FROM northstar.inventory_snapshots
WHERE stock_on_hand < 0
   OR stock_reserved < 0
   OR stock_available < 0
LIMIT 100;
-- (no such records)

-- check stock reconciliation
SELECT *
FROM northstar.inventory_snapshots
WHERE stock_available <> stock_on_hand - stock_reserved
LIMIT 100;
-- (no such cases)

-- investigate reserved stock greater than stock on hand
SELECT *
FROM northstar.inventory_snapshots
WHERE stock_reserved > stock_on_hand
LIMIT 100;
-- (no such cases)



-- ============================================================
-- CUSTOMERS
-- ============================================================

-- understand the data
SELECT *
FROM northstar.customers
LIMIT 10;
/*
[Ten sample customer records omitted from the public copy.]

Since it's made-up dataset with madeup entity and business, phone can't be stored like this. Having 120000 rows, it's very likely that some numbers can be real numbers of real people. The column should be anonymized the way email was.
*/

-- Anonymize phone numbers and emails!
UPDATE northstar.customers
	SET email = SPLIT_PART(email, '@', 1) || '@example.com'
	WHERE email IS NOT NULL;

UPDATE northstar.customers
	SET phone = 'PHONE-' || LPAD(customer_id::TEXT, 6, '0')
	WHERE phone IS NOT NULL;

-- run first 10 rows again to check
SELECT *
FROM northstar.customers
LIMIT 10;
-- (changes overwritten and confirmed)

-- check for duplicates
SELECT
    customer_id,
    COUNT(*) AS occurences
FROM northstar.customers
GROUP BY customer_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- datetime range in the table
SELECT
    MIN(registered_at_utc) AS range_start,
    MAX(registered_at_utc) AS range_end
FROM northstar.customers;
-- (2018-01-01 to 2026-01-01)

-- check categorical values for inconsistencies
SELECT
    DISTINCT signup_channel
FROM northstar.customers;
-- (clean)

SELECT
    DISTINCT loyalty_tier
FROM northstar.customers;
-- (clean)

SELECT
    DISTINCT account_status
FROM northstar.customers;
-- (clean)

SELECT
    DISTINCT marketing_consent
FROM northstar.customers;
-- ([null], true, false)

SELECT
    DISTINCT source_system
FROM northstar.customers;
-- (clean)

-- investigate NULL profile fields
SELECT
    COUNT(*) AS total_customers,
    COUNT(*) FILTER (WHERE email IS NULL) AS null_email,
    COUNT(*) FILTER (WHERE phone IS NULL) AS null_phone,
    COUNT(*) FILTER (WHERE birth_date IS NULL) AS null_birth_date,
    COUNT(*) FILTER (WHERE home_city IS NULL) AS null_home_city,
    COUNT(*) FILTER (WHERE home_postal_code IS NULL) AS null_home_postal_code,
    COUNT(*) FILTER (WHERE marketing_consent IS NULL) AS null_marketing_consent
FROM northstar.customers;
-- (mild realistic messiness - for this analysis it's not critical and can stay as it is)

-- inspect NULL home city
SELECT *
FROM northstar.customers
WHERE home_city IS NULL
LIMIT 50;
-- (no missing home_city info)

-- check home-city values for inconsistencies
SELECT
    DISTINCT home_city
FROM northstar.customers
ORDER BY home_city;
-- (similar situation like in ORDERS table)

-- Clean and standardize city names
UPDATE northstar.customers
	SET home_city = INITCAP(home_city);

UPDATE northstar.customers
	SET home_city = 'Gdańsk'
	WHERE home_city = 'Gdansk';

UPDATE northstar.customers
	SET home_city = 'Kraków'
	WHERE home_city = 'Krakow';

UPDATE northstar.customers
	SET home_city = 'Łódź'
	WHERE home_city = 'Lodz';

UPDATE northstar.customers
	SET home_city = 'Poznań'
	WHERE home_city = 'Poznan';

UPDATE northstar.customers
	SET home_city = 'Warszawa'
	WHERE home_city = 'Warsaw';

UPDATE northstar.customers
	SET home_city = 'Wrocław'
	WHERE home_city = 'Wroclaw';
-- (result - 20 distinct home cities)

-- basic birth-date sanity check
SELECT
    MIN(birth_date) AS earliest_birth_date,
    MAX(birth_date) AS latest_birth_date
FROM northstar.customers;
-- ("1943-01-03"	"2008-01-01")



-- ============================================================
-- EMPLOYEES
-- ============================================================

-- understand the data
SELECT *
FROM northstar.employees
LIMIT 10;

-- check for duplicates
SELECT
    employee_id,
    COUNT(*) AS occurences
FROM northstar.employees
GROUP BY employee_id
HAVING COUNT(*) > 1;
-- (no duplicates)

-- check employee-code uniqueness
SELECT
    employee_code,
    COUNT(*) AS occurences
FROM northstar.employees
GROUP BY employee_code
HAVING COUNT(*) > 1;
-- (no duplicates)

-- date range in the table
SELECT
    MIN(hired_date) AS hired_range_start,
    MAX(hired_date) AS hired_range_end,
    MIN(terminated_date) AS terminated_range_start,
    MAX(terminated_date) AS terminated_range_end
FROM northstar.employees;
-- (makes sense)

-- check categorical values for inconsistencies
SELECT
    DISTINCT department
FROM northstar.employees
ORDER BY department;
-- (clean)

SELECT
    DISTINCT team_name
FROM northstar.employees
ORDER BY team_name;
-- (clean)

SELECT
    DISTINCT job_title
FROM northstar.employees
ORDER BY job_title;
-- (clean)

SELECT
    DISTINCT employment_status
FROM northstar.employees;
-- (clean)

SELECT
    DISTINCT source_system
FROM northstar.employees;
-- (one value - 'workday_sim')

-- investigate NULL managers
SELECT *
FROM northstar.employees
WHERE manager_employee_id IS NULL
LIMIT 50;
-- (one row - the CEO - everyone reports to them - makes sense)

-- investigate NULL home locations
SELECT *
FROM northstar.employees
WHERE home_location_id IS NULL
LIMIT 50;
-- (includes positions in hybrid/remote model plus top management)

-- investigate NULL team names
SELECT *
FROM northstar.employees
WHERE team_name IS NULL
LIMIT 50;
-- (no such records)

-- sanity-check employment status vs termination date
SELECT DISTINCT employment_status
FROM northstar.employees
WHERE terminated_date IS NOT NULL;
-- (one value - 'terminated')