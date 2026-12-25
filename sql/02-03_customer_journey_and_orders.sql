/*
Stage 2. Map the measurable customer / revenue journey

The investigation example behind the analytical decision:

SELECT 
	s.session_id AS unique_session,
	e.*
FROM northstar.sessions s
LEFT JOIN northstar.web_events e
ON s.session_id=e.session_id
WHERE started_at_utc >= TIMESTAMPTZ '2024-09-01 00:00:00+00'
	AND started_at_utc < TIMESTAMPTZ '2025-09-01 00:00:00+00'
	AND s.session_id = 798256
ORDER BY unique_session, event_ts_utc;

798256	4502648	"e7100000-0000-0001-0000-00000044b478"	798256		"2024-09-01 22:06:10.432673+02"	"session_start"	"android"				"6.4.0"		"2024-09-01 22:06:59.017552+02"	"mobile_event_stream"
798256	4502649	"e7100000-0000-0001-0000-00000044b479"	798256		"2024-09-01 22:06:28.803055+02"	"page_view"	"android"	"home"			"6.4.0"		"2024-09-01 22:08:36.391745+02"	"mobile_event_stream"
798256	4502650	"e7100000-0000-0001-0000-00000044b47a"	798256		"2024-09-01 22:06:48.670482+02"	"product_view"	"android"	"product_detail"	2400		"6.4.0"		"2024-09-01 22:07:45.347784+02"	"mobile_event_stream"
798256	4502651	"e7100000-0000-0001-0000-00000044b47b"	798256		"2024-09-01 22:07:05.626689+02"	"add_to_cart"	"android"	"product_detail"	2400		"6.4.0"		"2024-09-01 22:09:36.716775+02"	"mobile_event_stream"
798256	4502652	"e7100000-0000-0001-0000-00000044b47c"	798256		"2024-09-01 22:07:22.316224+02"	"cart_view"	"android"	"cart"	2400		"6.4.0"		"2024-09-01 22:07:44.685394+02"	"mobile_event_stream"
798256	4502653	"e7100000-0000-0001-0000-00000044b47d"	798256		"2024-09-01 22:07:40.290767+02"	"add_to_cart"	"android"	"product_detail"	2400		"6.4.0"		"2024-09-01 22:07:56.767794+02"	"mobile_event_stream"
798256	4502654	"e7100000-0000-0001-0000-00000044b47e"	798256		"2024-09-01 22:08:01.41774+02"	"product_view"	"android"	"product_detail"	2400		"6.4.0"		"2024-09-01 22:09:57.468933+02"	"mobile_event_stream"
798256	4502655	"e7100000-0000-0001-0000-00000044b47f"	798256		"2024-09-01 22:08:18.784967+02"	"checkout_start"	"android"	"checkout"		5008	"6.4.0"		"2024-09-01 22:09:52.024463+02"	"mobile_event_stream"
798256	4502656	"e7100000-0000-0001-0000-00000044b480"	798256		"2024-09-01 22:08:37.536707+02"	"shipping_selected"	"android"	"checkout"		5008	"6.4.0"		"2024-09-01 22:11:34.731945+02"	"mobile_event_stream"
798256	4502657	"e7100000-0000-0001-0000-00000044b481"	798256		"2024-09-01 22:08:55.491533+02"	"payment_start"	"android"	"checkout"		5008	"6.4.0"		"2024-09-01 22:11:45.215947+02"	"mobile_event_stream"
798256	4502658	"e7100000-0000-0001-0000-00000044b482"	798256		"2024-09-01 22:09:11.348777+02"	"product_view"	"android"	"product_detail"	2400		"6.4.0"		"2024-09-01 22:10:15.072965+02"	"mobile_event_stream"
798256	4502659	"e7100000-0000-0001-0000-00000044b483"	798256		"2024-09-01 22:09:31.179934+02"	"purchase"	"android"	"confirmation"		5008	"6.4.0"	"{""currency"": ""PLN""}"	"2024-09-01 22:11:02.112871+02"	"mobile_event_stream"
798256	4502660	"e7100000-0000-0001-0000-00000044b484"	798256		"2024-09-01 22:09:46.801395+02"	"session_end"	"android"				"6.4.0"		"2024-09-01 22:11:10.730814+02"	"mobile_event_stream"


SELECT *
FROM northstar.orders
WHERE order_id = 5008;

5008	"NS-2024-00005008"		798256	"android"			"2024-09-01 22:38:09"	"Europe/Warsaw"	"fulfilled"	"parcel_locker"	"Lublin"	"20-001"	1138.00	1138.00	0.00	0.00	1138.00	212.79	"PLN"		"mobile_order"


SELECT *
FROM northstar.products
WHERE product_id = 2400;

2400	"NS-002400"	"Hair Dryer Smart H663"	15	69	27	"2018-09-24"		139.00	54.61	"active"	false	0.603


SELECT *
FROM northstar.order_items
WHERE order_id = 5008;

11569	5008	1	2400	1	0	129.00	129.00	0.00	52.02	24.12	"fulfilled"	
11570	5008	2	2455	1	0	1009.00	1009.00	0.00	386.20	188.67	"fulfilled"	



Digital event telemetry cannot reliably reconstruct complete baskets, so pre-order leakage is measured behaviorally, while monetary leakage will be quantified only from authoritative order/payment/return records.


ANALYTICAL WORKFLOW:

CUSTOMER JOURNEY                          REVENUE JOURNEY

Observed cart intent
        │
        ▼
Checkout start
        │
        ▼
Payment start
        │
        ▼
Purchase / order created ───────────────► Ordered value
                                               │
                                               ├─ discounts
                                               ▼
                                           Sold value
                                               │
                                               ├─ failed payment
                                               ├─ cancellations
                                               ▼
                                         Completed sales
                                               │
                                               ├─ refunds
                                               ▼
                                       Net retained sales

Date range: September 1st, 2024 - August 31st, 2025.

Baseline population: online sessions that have started within those 365 days.

(it takes some time to process returns, that's why I didn't go with canonical 2025 full year - the data cuts off on December 31st, 2025)


*/

-- Already coding (probably stage 3 or 5)
-- Step 1. Create the population of sessions 
WITH digital_events_population AS (
SELECT 
	s.session_id AS unique_session,
	e.*
FROM northstar.sessions s
JOIN northstar.web_events e
ON s.session_id=e.session_id
WHERE started_at_utc >= TIMESTAMPTZ '2024-09-01 00:00:00+00'
	AND started_at_utc < TIMESTAMPTZ '2025-09-01 00:00:00+00'
),

-- (OUR POPULATION: 3,067,127 WEB_EVENTS ACROSS 528,972 SESSIONS)

-- Step 2. For each session, compute ever-reached flag for each major stage, plus associated order_id if reached at least checkout stage
ever_reached_per_session AS (
SELECT 
	unique_session,
	MAX(CASE WHEN event_name = 'add_to_cart' THEN 1 ELSE 0 END) AS cart_reached,
	MAX(CASE WHEN event_name = 'checkout_start' THEN 1 ELSE 0 END) AS checkout_reached,
	MAX(CASE WHEN event_name = 'payment_start' THEN 1 ELSE 0 END) AS payment_reached,
	MAX(CASE WHEN event_name = 'purchase' THEN 1 ELSE 0 END) AS purchased,
	MAX(order_id) AS associated_order_id
FROM digital_events_population
GROUP BY unique_session
),

-- Step 3. Sum events by stages
event_totals AS (
SELECT
	COUNT(*) AS total_eligible_sessions,
	SUM(cart_reached) AS total_carted,
	SUM(checkout_reached) AS total_checkout_started,
	SUM(payment_reached) AS total_payment_started,
	SUM(purchased) AS total_purchased,
	COUNT(associated_order_id) AS associated_orders_count
FROM ever_reached_per_session
)

/*
OUTPUT:
total_eligible_sessions	total_carted	total_checkout_started	total_payment_started	total_purchased	associated_orders_count
528972	188629	72876	72876	72876	72876

All last 4 values are the same, suggesting that 100% of checkouts converted to successfull payments and later to successfully placed orders.
This is very unlikely in a real business flow.

HYPOTHESIS: Digital events associated with cancelled or failed payments aren't represented in web_events table
*/

-- Step 1. Return orders that were flagged as 'purchased' in digital events with payment_succeded flag from payment_attempts
SELECT 
	SUM(ever_succeeded) AS actual_successful_payments,
	COUNT(*) AS web_events_successful,
	SUM(ever_succeeded)::NUMERIC / COUNT(*) * 100 AS payment_success_rate_pct
FROM (
SELECT 
	p.order_id,
	MAX(CASE WHEN status = 'succeeded' THEN 1 ELSE 0 END) AS ever_succeeded
FROM northstar.payment_attempts p
INNER JOIN ever_reached_per_session e
	ON e.associated_order_id=p.order_id
GROUP BY p.order_id
) AS payments_matching;

/*
OUTPUT:
actual_successful_payments	web_events_successful	payment_success_rate_pct
72344	72876	99.26999286459190954500

Confirmed that successfully paid actual orders count associated with our sessions population is 0.7% less of that based on digital event tracking
*/


-- For easier retreival, save the funnel baseline of eligible-session-level granularity as a materialized view
-- EXECUTE ONCE!
/*
CREATE MATERIALIZED VIEW northstar.mv_ever_reached_per_session AS (
WITH digital_events_population AS (
SELECT 
	s.session_id AS unique_session,
	e.*
FROM northstar.sessions s
JOIN northstar.web_events e
ON s.session_id=e.session_id
WHERE started_at_utc >= TIMESTAMPTZ '2024-09-01 00:00:00+00'
	AND started_at_utc < TIMESTAMPTZ '2025-09-01 00:00:00+00'
)

SELECT 
	unique_session,
	MAX(CASE WHEN event_name = 'add_to_cart' THEN 1 ELSE 0 END) AS cart_reached,
	MAX(CASE WHEN event_name = 'checkout_start' THEN 1 ELSE 0 END) AS checkout_reached,
	MAX(CASE WHEN event_name = 'payment_start' THEN 1 ELSE 0 END) AS payment_reached,
	MAX(CASE WHEN event_name = 'purchase' THEN 1 ELSE 0 END) AS purchased,
	MAX(order_id) AS associated_order_id
FROM digital_events_population
GROUP BY unique_session
ORDER BY unique_session
);
*/

-- Step 2. Compare the actual_successful_payments = 72344 with successfully placed orders based on ORDERS table

SELECT
	SUM(at_least_partially_fulfilled) AS actual_fulfilled_orders,
	COUNT(*) AS web_events_successful,
	SUM(at_least_partially_fulfilled)::NUMERIC / COUNT(*) * 100 AS fulfillment_success_rate_pct
FROM (
SELECT 
	o.order_id,
	CASE WHEN order_status != 'cancelled' THEN 1 ELSE 0 END AS at_least_partially_fulfilled
FROM northstar.orders o
INNER JOIN northstar.mv_ever_reached_per_session e
	ON e.associated_order_id=o.order_id
) AS orders_matched;

/*
OUTPUT:
actual_fulfilled_orders	web_events_successful	fulfillment_success_rate_pct
70182	72876	96.30330973159888029000

Confirmed again that web_events tracking isn't reliable to identify post checkout through fulfillment conversion and dropouts. 3.7% of orders relative to checkout-reached count failed to be even partially fulfilled
*/

-- Step 3. Last sanity-check: perform the same for ORDER_ITEMS table
--IGNORING PARTIAL CANCELLATIONS, WHICH IS STILL FULFILLMENT LEAKAGE

SELECT
	SUM(at_least_1_item_fulfilled) AS actual_fulfilled_orders,
	COUNT(*) AS web_events_successful,
	SUM(at_least_1_item_fulfilled)::NUMERIC / COUNT(*) * 100 AS fulfillment_success_rate_pct
FROM (
SELECT
	oi.order_id,
	MAX(CASE WHEN line_status != 'cancelled' THEN 1 ELSE 0 END) AS at_least_1_item_fulfilled
FROM northstar.order_items oi
INNER JOIN northstar.mv_ever_reached_per_session e
	ON e.associated_order_id=oi.order_id
GROUP BY order_id
) AS order_items_matched;

/*
OUTPUT:
actual_fulfilled_orders	web_events_successful	fulfillment_success_rate_pct
69684	72876	95.61995718755145727000

Different result than based on orders. Should be investigated!
Note: order fulfillment happens after it was placed, however data doesn't provide info regarding cancellations
*/

-- SANITY-CHECK AND INVESTIGATIONS
-- 1)
-- sanity-checked if there are more than 1 associated orders with any session
WITH digital_events_population AS (
SELECT 
	s.session_id AS unique_session,
	e.*
FROM northstar.sessions s
JOIN northstar.web_events e
ON s.session_id=e.session_id
WHERE started_at_utc >= TIMESTAMPTZ '2024-09-01 00:00:00+00'
	AND started_at_utc < TIMESTAMPTZ '2025-09-01 00:00:00+00'
),

cte AS (
SELECT 
	unique_session,
	MAX(CASE WHEN event_name = 'add_to_cart' THEN 1 ELSE 0 END) AS cart_reached,
	MAX(CASE WHEN event_name = 'checkout_start' THEN 1 ELSE 0 END) AS checkout_reached,
	MAX(CASE WHEN event_name = 'payment_start' THEN 1 ELSE 0 END) AS payment_reached,
	MAX(CASE WHEN event_name = 'purchase' THEN 1 ELSE 0 END) AS purchased,
	COUNT(DISTINCT order_id) AS associated_orders
FROM digital_events_population
GROUP BY unique_session
)

SELECT *
FROM cte
WHERE associated_orders > 1;

/*
0 rows returned: MAX(order_id) is fine inside the materialized view
*/

-- 2)
-- sanity-check of 188,629 carted sessions againt orders.session_id corresponding count
SELECT
	COUNT(session_web) AS sessions_carted,
	COUNT(session_orders) AS sessions_in_orders,
	COUNT(order_web) AS associated_orders_carted,
	COUNT(order_orders) AS associated_backend_orders
FROM (
SELECT
	mv.unique_session AS session_web,
	o.session_id AS session_orders,
	mv.associated_order_id AS order_web,
	o.order_id AS order_orders
FROM northstar.mv_ever_reached_per_session mv
LEFT JOIN northstar.orders o
	ON mv.unique_session=o.session_id
WHERE cart_reached = 1
) AS web_population_to_orders;

/*
OUTPUT:
sessions_carted	sessions_in_orders	associated_orders_carted	associated_backend_orders
188629	57034	57034	57034

The reason of being significantly less than the established purchased-session population of 72,876, is that some sessions don't have add_to_cart event, but do have checkout, payment and purchase events in the digital tracker.
Omitting those sessions would leave out legitimate portion of successfull associated payments and fulfilled orders 
*/

-- 3)
-- explain the 498-order header/item discrepancy
WITH orders_population AS (
SELECT 
	o.order_id,
	MAX(CASE WHEN o.order_status != 'cancelled' THEN 1 ELSE 0 END) AS at_least_partially_fulfilled,
	MAX(CASE WHEN oi.line_status != 'cancelled' THEN 1 ELSE 0 END) AS at_least_1_item_fulfilled
FROM northstar.orders o
INNER JOIN northstar.mv_ever_reached_per_session e
	ON e.associated_order_id=o.order_id
INNER JOIN northstar.order_items oi
	ON o.order_id=oi.order_id
GROUP BY o.order_id
)
--select all from orders within 498 discrepancy orders
SELECT
	DISTINCT order_status
FROM northstar.orders 
WHERE order_id IN (
SELECT
	order_id
FROM orders_population
WHERE at_least_partially_fulfilled = 1
	AND at_least_1_item_fulfilled = 0
	);
/*
OUTPUT:
order_status
partially_cancelled

All 498 orders are 'partially_cancelled' according to orders table
*/

WITH orders_population AS (
SELECT 
	o.order_id,
	MAX(CASE WHEN o.order_status != 'cancelled' THEN 1 ELSE 0 END) AS at_least_partially_fulfilled,
	MAX(CASE WHEN oi.line_status != 'cancelled' THEN 1 ELSE 0 END) AS at_least_1_item_fulfilled
FROM northstar.orders o
INNER JOIN northstar.mv_ever_reached_per_session e
	ON e.associated_order_id=o.order_id
INNER JOIN northstar.order_items oi
	ON o.order_id=oi.order_id
GROUP BY o.order_id
)
-- same for order_item table check
SELECT
	DISTINCT line_status
FROM northstar.order_items 
WHERE order_id IN (
SELECT
	order_id
FROM orders_population
WHERE at_least_partially_fulfilled = 1
	AND at_least_1_item_fulfilled = 0
	);

/*
OUTPUT:
line_status
cancelled

Apparently, these 498 orders have only 1 item-line and should be marked as 'cancelled' in the orders table
*/

SELECT *
FROM northstar.orders
WHERE order_id IN (57, 559, 1021);

/*
57	"NS-2025-00000057"		1218245	"web"			"2025-06-24 10:31:56"	"Europe/Warsaw"	"partially_cancelled"	"parcel_locker"	"Łódź"	"90-001"	218.00	200.56	17.44	9.99	210.55	37.50	"PLN"	"2025-06-24 12:11:56"	"ecommerce_core"
559	"NS-2025-00000559"	56449	1144468	"android"		24	"2025-05-07 15:39:56"	"Europe/Warsaw"	"partially_cancelled"	"click_collect"	"Poznań"	"60-001"	149.00	149.00	0.00	0.00	149.00	27.86	"PLN"	"2025-05-07 20:44:56"	"mobile_order"
1021	"NS-2024-00001021"	95237	943666	"ios"			"2024-12-13 22:51:05"	"Europe/Warsaw"	"partially_cancelled"	"home_delivery"	"Poznań"	"60001"	809.00	784.73	24.27	0.00	784.73	146.74	"PLN"	"2024-12-14 13:39:05"	"mobile_order"
*/

SELECT *
FROM northstar.order_items
WHERE order_id IN (57, 559, 1021);

/*
134	57	1	242	2	2	109.00	100.28	17.44	50.00	37.50	"cancelled"	"2025-06-24 12:11:56"
1268	559	1	3395	1	1	149.00	149.00	0.00	68.17	27.86	"cancelled"	"2025-05-07 20:44:56"
2332	1021	1	3553	1	1	809.00	784.73	24.27	269.42	146.74	"cancelled"	"2024-12-14 13:39:05"

Confirmed, based on thorough check of 3 orders within 498 population.
SUCCESSFULLY FULFILLED POPULATION ESTABLISHED FROM ORDER_ITEMS TABLE SHOULD BE A BASELINE FOR THE FOLLOWING ANALYSIS
*/

----------------------------------------------------------

-- Stage 3. Create leakage taxonomy

-- Backend placed orders reference table based on order_items with fulfillment status
-- monetary / order population
-- materialized view for faster querying in the next stages - should be run ONCE!
CREATE MATERIALIZED VIEW northstar.mv_leakage_before_shipments_returns AS (
WITH monetary_population AS (
SELECT
	o.session_id,
	o.order_id AS backend_order_id
FROM northstar.orders o
JOIN northstar.sessions s
ON s.session_id=o.session_id
WHERE started_at_utc >= TIMESTAMPTZ '2024-09-01 00:00:00+00'
	AND started_at_utc < TIMESTAMPTZ '2025-09-01 00:00:00+00'
),

payments_final_outcome AS (
SELECT 
	p.order_id,
	MAX(CASE WHEN status = 'succeeded' THEN 1 ELSE 0 END) AS payment_successfull
FROM northstar.payment_attempts p
INNER JOIN monetary_population m
	ON m.backend_order_id=p.order_id
GROUP BY p.order_id
),

baselinetable AS (
SELECT
	oi.order_id,
	SUM(quantity) AS units_ordered,
	SUM(quantity_cancelled) AS units_cancelled,
	SUM(quantity) - SUM(quantity_cancelled) AS units_remain,
	SUM(quantity * sold_unit_price) AS ordered_merchandise_value,
	SUM(quantity_cancelled * sold_unit_price) AS cancelled_amount,
	MAX(payment_successfull) AS payment_successfull
FROM northstar.order_items oi
INNER JOIN monetary_population m
	ON m.backend_order_id=oi.order_id
INNER JOIN payments_final_outcome p
	ON p.order_id=oi.order_id
GROUP BY oi.order_id
)

-- compute ready monetary fields, differentiating payment leakage and fulfillment leakage
SELECT 
	*,
	CASE WHEN payment_successfull = 0 THEN ordered_merchandise_value ELSE 0 END AS payment_leakage_amount,
	CASE WHEN units_cancelled > 0 AND payment_successfull = 1 THEN cancelled_amount ELSE 0 END AS cancellation_leakage_amount,
	ordered_merchandise_value - (CASE WHEN payment_successfull = 0 THEN ordered_merchandise_value ELSE 0 END) - (CASE WHEN units_cancelled > 0 AND payment_successfull = 1 THEN cancelled_amount ELSE 0 END) AS retained_amount_before_shipments_returns
FROM baselinetable
);

/*
The intermediate baseline table with quantified payment and fulfillment leakage. Before touching shipments and returns. Still I need to connect the funnel conversion to it, which I realise would be only based on estimates.
*/

-- quick test if any backend orders have 0 payment attempts
SELECT
	o.order_id,
	COUNT(payment_attempt_id) AS total_attempts
FROM northstar.orders o
LEFT JOIN northstar.payment_attempts p
ON o.order_id=p.order_id
GROUP BY o.order_id
HAVING COUNT(payment_attempt_id) < 1;
-- (0 ROWS - each order has AT LEAST ONE corresponding payment attempt)

--check if any session in orders table has more than 1 associated order
WITH monetary_population AS (
SELECT
	o.session_id,
	o.order_id AS backend_order_id
FROM northstar.orders o
JOIN northstar.sessions s
ON s.session_id=o.session_id
WHERE started_at_utc >= TIMESTAMPTZ '2024-09-01 00:00:00+00'
	AND started_at_utc < TIMESTAMPTZ '2025-09-01 00:00:00+00'
)

SELECT
	session_id,
	COUNT(backend_order_id) AS associated_backend_orders
FROM monetary_population
GROUP BY session_id
ORDER BY associated_backend_orders DESC
LIMIT 5;

/*
923355	1
1315627	1
1095349	1
1073175	1
1094884	1

No, each session inside the monatary population has EXACTLY ONE associated backend order
*/

