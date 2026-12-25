-- Stage 5. Quantify leakage
-- Step 1. Start reconciling shipments
SELECT *
FROM northstar.mv_leakage_before_shipments_returns;

SELECT
	*
FROM northstar.shipment_items
WHERE order_item_id IN (5,6,7,8,9);

SELECT
	*
FROM northstar.order_items;

SELECT
	*
FROM northstar.shipments;

SELECT
	*
FROM northstar.shipment_events;

-- On the order level, compare the total units_remain vs quantity_shipped
WITH shipments_reconcile AS (
SELECT
	oi.order_id,
	SUM(shi.quantity_shipped) AS quantity_shipped
FROM northstar.order_items oi
LEFT JOIN northstar.shipment_items shi
ON oi.order_item_id=shi.order_item_id
WHERE order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
)
GROUP BY oi.order_id
)

-- Step 2. Investigate rows where units_remain <> quantity_shipped (using a subquery)
SELECT
	*
FROM (

SELECT 
	mv.*,
	COALESCE(sh.quantity_shipped, 0) AS quantity_shipped,
	mv.units_remain <> COALESCE(sh.quantity_shipped, 0) AS not_delivered
FROM northstar.mv_leakage_before_shipments_returns mv
JOIN shipments_reconcile sh
ON mv.order_id=sh.order_id
) AS mat_view_plus_shipments

WHERE not_delivered = true;

/*
70 rows - every single one of them is a never-succeeded payment. Makes total sense.

Previously, during the data quality check at Stage 01, only 2 possible values in shipment_status in shipments table were identified: 'collected' and 'delivered'.

Conclusion - in our analysis the "shipment leakage" wasn't identified at all. Fulfilment creates no direct revenue leakage.
*/

/* last check:
a) units_remain total sum across all paid orders
*/
SELECT
	SUM(units_remain) AS total_non_cancelled_units
FROM northstar.mv_leakage_before_shipments_returns
WHERE payment_successfull=1;
-- (204425)

/*
b) SUM of shipment_items.quantity_shipped across all shipments (paid only)
*/

SELECT
	SUM(shi.quantity_shipped) AS quantity_shipped
FROM northstar.order_items oi
LEFT JOIN northstar.shipment_items shi
ON oi.order_item_id=shi.order_item_id
WHERE order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
		WHERE payment_successfull=1
)
-- (204425)

/*
Check successfull
*/

-- another check
SELECT
	SUM(quantity) AS total_quantity,
	SUM(quantity_cancelled) AS total_quantity_cancelled,
	SUM(quantity) - SUM(quantity_cancelled) as difference,
	SUM(shi.quantity_shipped) AS total_quantity_shipped
FROM northstar.order_items oi
LEFT JOIN northstar.shipment_items shi
ON oi.order_item_id=shi.order_item_id
WHERE order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
		WHERE payment_successfull=1
);
/*
213246	8821	204425	204425
Now we can conclude that no additional direct shipment leakage was identified, assuming the terminal statuses are successful.
*/

-- Step 3. Reconciling returns on item level (+ unclear situation with one of returns)
SELECT *
FROM northstar.returns
WHERE return_id = 49;
/*
49	352	8179	"2025-05-22 16:54:51.70618"	"Europe/Warsaw"			"store_counter"	"in_transit"	0.00		"store_returns"
*/

SELECT *
FROM northstar.return_items
WHERE order_item_id IN (823,824);
/*
77	49	823	2	"wrong_item"	"opened"	true	0.00	
76	49	824	1	"changed_mind"	"used"	true	0.00	

Does 'in-transit' mean it was accepted to return without refund, or refund has never been completed?
*/


--bring shipments to the basetable
WITH shipments_reconcile AS (
SELECT
	oi.order_id,
	SUM(shi.quantity_shipped) AS quantity_shipped
FROM northstar.order_items oi
LEFT JOIN northstar.shipment_items shi
ON oi.order_item_id=shi.order_item_id
WHERE order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
)
GROUP BY oi.order_id
),

-- returns ITEM_LEVEL
returns_item_level AS (
SELECT
	r.order_id,
	ri.order_item_id,
	ri.quantity_returned,
	ri.refund_amount
FROM northstar.returns r
JOIN northstar.return_items ri
ON r.return_id=ri.return_id
WHERE r.order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
		WHERE payment_successfull=1
	) --reduce to our successfully paid order population
),

-- returns ORDER LEVEL
returns_order_level AS (
SELECT
	order_id,
	SUM(quantity_returned) AS quantity_requested_to_return,
	SUM(refund_amount) AS total_actual_refund
FROM returns_item_level
GROUP BY order_id
)

SELECT 
	mv.*,
	COALESCE(sh.quantity_shipped, 0) AS quantity_shipped,
	COALESCE(quantity_requested_to_return, 0) AS quantity_requested_to_return,
	COALESCE(total_actual_refund, 0) AS refund_amount
FROM northstar.mv_leakage_before_shipments_returns mv
LEFT JOIN shipments_reconcile sh
ON mv.order_id=sh.order_id
LEFT JOIN returns_order_level ro
ON mv.order_id=ro.order_id;

/*
For some orders, the refund amount overlaps with cancellation amount, needs further investigation to correctly quantify Return Leakage
*/

SELECT
	*
FROM northstar.returns
WHERE return_status = 'in_transit'
ORDER BY refund_amount DESC;
-- ALL returns with 'in-transit' status have 0 refunds in total, so it doesn't affect the leakage anyway.

SELECT
	*
FROM northstar.returns
WHERE return_status = 'received'
ORDER BY refund_amount DESC;
-- similar for 'received' - no instances with any refund >0

SELECT
	*
FROM northstar.returns
WHERE return_status = 'requested'
ORDER BY refund_amount DESC;
-- same for 'requested'

SELECT
	*
FROM northstar.returns
WHERE return_status = 'completed'
ORDER BY refund_amount;
-- for 'completed' ALL refunds are > 0

SELECT
	*
FROM northstar.returns
WHERE return_status = 'rejected'
ORDER BY refund_amount DESC;
-- no refunds at all, makes sense

SELECT
	*
FROM northstar.returns
WHERE return_status = 'cancelled'
ORDER BY refund_amount DESC;
-- same as above for 'cancelled'

/*
Whenever the refund_amount is greater than zero, it means that at least one of items requested for return actually were accepted and refunded.
The subset of first 50 rows with the greatest cancelled_amount illustrate this well. Some items within orders may have been reported, but customer may change their mind to keep it, or the return was rejected after inspection.
We consider the 'refund_amount' as a source of truth for the "return leakage", since return statuses on item and order level may be inconsistent.

"order_id"	"units_ordered"	"units_cancelled"	"units_remain"	"ordered_merchandise_value"	"cancelled_amount"	"payment_successfull"	"payment_leakage_amount"	"cancellation_leakage_amount"	"retained_amount_before_shipments_returns"	"quantity_shipped"	"quantity_requested_to_return"	"refund_amount"
141928	8	8	0	31560.20	31560.20	1	0	31560.20	0.00	0	0	0
187516	9	9	0	28529.60	28529.60	0	28529.60	0	0.00	0	0	0
49666	8	8	0	22002.00	22002.00	1	0	22002.00	0.00	0	0	0
6856	8	8	0	21092.00	21092.00	0	21092.00	0	0.00	0	0	0
124333	5	5	0	20338.65	20338.65	0	20338.65	0	0.00	0	0	0
134980	5	5	0	18575.20	18575.20	1	0	18575.20	0.00	0	0	0
116991	4	4	0	18156.00	18156.00	1	0	18156.00	0.00	0	0	0
10401	4	4	0	17123.10	17123.10	1	0	17123.10	0.00	0	0	0
56969	5	5	0	16133.50	16133.50	1	0	16133.50	0.00	0	0	0
62398	3	3	0	15797.00	15797.00	0	15797.00	0	0.00	0	0	0
134804	4	4	0	15576.00	15576.00	0	15576.00	0	0.00	0	0	0
151123	6	6	0	15074.00	15074.00	1	0	15074.00	0.00	0	0	0
114603	6	6	0	14912.35	14912.35	0	14912.35	0	0.00	0	0	0
33961	6	6	0	14860.64	14860.64	1	0	14860.64	0.00	0	0	0
67080	5	5	0	14068.99	14068.99	1	0	14068.99	0.00	0	0	0
185700	8	8	0	14056.99	14056.99	1	0	14056.99	0.00	0	0	0
183660	4	4	0	14006.20	14006.20	1	0	14006.20	0.00	0	0	0
61545	5	5	0	13975.00	13975.00	1	0	13975.00	0.00	0	0	0
28519	6	6	0	13627.75	13627.75	1	0	13627.75	0.00	0	0	0
148879	4	4	0	13524.20	13524.20	1	0	13524.20	0.00	0	0	0
137339	4	4	0	13135.55	13135.55	1	0	13135.55	0.00	0	0	0
145388	4	4	0	13076.00	13076.00	1	0	13076.00	0.00	0	0	0
125953	5	5	0	12805.00	12805.00	0	12805.00	0	0.00	0	0	0
9183	3	3	0	12477.73	12477.73	1	0	12477.73	0.00	0	0	0
117294	5	5	0	12270.30	12270.30	1	0	12270.30	0.00	0	0	0
62185	4	4	0	11807.55	11807.55	1	0	11807.55	0.00	0	0	0
23618	2	2	0	11400.48	11400.48	1	0	11400.48	0.00	0	0	0
191731	3	3	0	11167.00	11167.00	0	11167.00	0	0.00	0	0	0
117032	3	3	0	10607.00	10607.00	1	0	10607.00	0.00	0	0	0
134695	5	5	0	10494.10	10494.10	0	10494.10	0	0.00	0	0	0
18606	5	5	0	10165.00	10165.00	1	0	10165.00	0.00	0	0	0
17955	2	2	0	10038.00	10038.00	1	0	10038.00	0.00	0	0	0
65575	4	4	0	9956.00	9956.00	1	0	9956.00	0.00	0	0	0
76854	3	3	0	9857.00	9857.00	1	0	9857.00	0.00	0	0	0
70872	4	4	0	9740.55	9740.55	0	9740.55	0	0.00	0	0	0
159252	3	3	0	9597.00	9597.00	0	9597.00	0	0.00	0	0	0
56795	2	2	0	9258.00	9258.00	0	9258.00	0	0.00	0	0	0
177925	8	2	6	23102.00	8978.00	1	0	8978.00	14124.00	6	0	0
119459	4	4	0	8956.00	8956.00	1	0	8956.00	0.00	0	0	0
6481	2	2	0	8928.00	8928.00	1	0	8928.00	0.00	0	0	0
198478	2	2	0	8898.00	8898.00	1	0	8898.00	0.00	0	0	0
79598	2	2	0	8848.00	8848.00	1	0	8848.00	0.00	0	0	0
60438	3	3	0	8727.00	8727.00	1	0	8727.00	0.00	0	0	0
22134	2	2	0	8598.00	8598.00	1	0	8598.00	0.00	0	0	0
107742	3	2	1	12437.00	8598.00	1	0	8598.00	3839.00	1	1	3839.00
144625	5	5	0	8537.45	8537.45	1	0	8537.45	0.00	0	0	0
89518	3	3	0	8486.78	8486.78	0	8486.78	0	0.00	0	0	0
26260	9	2	7	19260.98	8338.00	1	0	8338.00	10922.98	7	1	0.00
7523	3	3	0	8307.00	8307.00	1	0	8307.00	0.00	0	0	0
16577	4	4	0	8136.00	8136.00	1	0	8136.00	0.00	0	0	0
*/

-- 1) check if monetary sources agree (returns vs return_items)
SELECT
	SUM(refund_amount) AS sum_refund_returns
FROM northstar.returns
WHERE order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
);
/* 
"sum_refund_returns"
6302820.61
*/

SELECT
	SUM(ri.refund_amount) AS sum_refund_return_items
FROM northstar.return_items ri
JOIN northstar.returns r
USING (return_id)
WHERE order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
);
/*
"sum_refund_return_items"
6302820.61
*/

-- 2) check if the refunded merchandise ever exceeds the retaining amount
WITH shipments_reconcile AS (
SELECT
	oi.order_id,
	SUM(shi.quantity_shipped) AS quantity_shipped
FROM northstar.order_items oi
LEFT JOIN northstar.shipment_items shi
ON oi.order_item_id=shi.order_item_id
WHERE order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
)
GROUP BY oi.order_id
),

-- returns ITEM_LEVEL
returns_item_level AS (
SELECT
	r.order_id,
	ri.order_item_id,
	ri.quantity_returned,
	ri.refund_amount
FROM northstar.returns r
JOIN northstar.return_items ri
ON r.return_id=ri.return_id
WHERE r.order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
		WHERE payment_successfull=1
	) --reduce to our successfully paid order population
),

-- returns ORDER LEVEL
returns_order_level AS (
SELECT
	order_id,
	SUM(quantity_returned) AS quantity_requested_to_return,
	SUM(refund_amount) AS total_actual_refund
FROM returns_item_level
GROUP BY order_id
)

SELECT
	*
FROM (
SELECT 
	mv.*,
	COALESCE(sh.quantity_shipped, 0) AS quantity_shipped,
	COALESCE(quantity_requested_to_return, 0) AS quantity_requested_to_return,
	COALESCE(total_actual_refund, 0) AS refund_amount
FROM northstar.mv_leakage_before_shipments_returns mv
LEFT JOIN shipments_reconcile sh
ON mv.order_id=sh.order_id
LEFT JOIN returns_order_level ro
ON mv.order_id=ro.order_id
) AS baseline
WHERE refund_amount > retained_amount_before_shipments_returns; --return flawed rows
/*
0 rows returned - check successfull
*/

-- Step 4. Locking the leakage funnel
WITH shipments_reconcile AS (
SELECT
	oi.order_id,
	SUM(shi.quantity_shipped) AS quantity_shipped
FROM northstar.order_items oi
LEFT JOIN northstar.shipment_items shi
ON oi.order_item_id=shi.order_item_id
WHERE order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
)
GROUP BY oi.order_id
),

-- returns ITEM_LEVEL
returns_item_level AS (
SELECT
	r.order_id,
	ri.order_item_id,
	ri.quantity_returned,
	ri.refund_amount
FROM northstar.returns r
JOIN northstar.return_items ri
ON r.return_id=ri.return_id
WHERE r.order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
		WHERE payment_successfull=1
	) --reduce to our successfully paid order population
),

-- returns ORDER LEVEL
returns_order_level AS (
SELECT
	order_id,
	SUM(quantity_returned) AS quantity_requested_to_return,
	SUM(refund_amount) AS total_actual_refund
FROM returns_item_level
GROUP BY order_id
)

SELECT 
	mv.*,
	COALESCE(sh.quantity_shipped, 0) AS quantity_shipped,
	COALESCE(quantity_requested_to_return, 0) AS quantity_requested_to_return,
	COALESCE(total_actual_refund, 0) AS return_leakage_amount,
	retained_amount_before_shipments_returns - COALESCE(total_actual_refund, 0) AS final_retained_revenue
FROM northstar.mv_leakage_before_shipments_returns mv
LEFT JOIN shipments_reconcile sh
ON mv.order_id=sh.order_id
LEFT JOIN returns_order_level ro
ON mv.order_id=ro.order_id;

-- additional checks
SELECT *
FROM northstar.returns
WHERE order_id = 31789
/*
"return_id"	"order_id"	"customer_id"	"requested_at_local"	"return_timezone"	"received_at_local"	"processed_at_local"	"return_channel"	"return_status"	"refund_amount"	"refund_method"	"source_system"
5581	31789	47984	"2025-04-20 05:58:58.931349"	"Europe/Warsaw"	"2025-04-24 04:45:24.294789"	"2025-04-24 23:41:08.218548"	"online_portal"	"completed"	500.65	"original_payment"	"returns_portal"
*/

SELECT *
FROM northstar.return_items
WHERE return_id = 5581
/*
"return_item_id"	"return_id"	"order_item_id"	"quantity_returned"	"reason_code"	"item_condition"	"restockable"	"refund_amount"	"inspection_notes"
8367	5581	73946	1	"changed_mind"	"like_new"	true	198.55	
8366	5581	73947	2	"changed_mind"	"unopened"	true	302.10

The total refunded amount (500.65) is less than ordered_merchandise_value / retained before returns (527.00)
*/

SELECT *
FROM northstar.orders
WHERE order_id = 31789

/*
"order_id"	"order_number"	"customer_id"	"session_id"	"order_channel"	"store_id"	"pickup_store_id"	"ordered_at_local"	"order_timezone"	"order_status"	"delivery_method"	"delivery_city"	"delivery_postal_code"	"item_list_amount"	"item_sold_amount"	"order_discount_amount"	"shipping_fee"	"order_total_amount"	"tax_amount"	"currency_code"	"cancelled_at_local"	"source_system"
31789	"NS-2025-00031789"	47984	1108711	"android"			"2025-04-12 21:30:37"	"Europe/Warsaw"	"fulfilled"	"parcel_locker"	"Kraków"	"30-001"	527.00	527.00	26.35	0.00	500.65	98.54	"PLN"		"mobile_order"

Apparently, discounts aren't considered in our funnel, which seem to be applied on an order level, not item-level.
*/

SELECT *
FROM northstar.order_items
WHERE order_id = 31789
/*
"order_item_id"	"order_id"	"line_number"	"product_id"	"quantity"	"quantity_cancelled"	"list_unit_price"	"sold_unit_price"	"item_discount_amount"	"unit_cost"	"tax_amount"	"line_status"	"cancelled_at_local"
73946	31789	1	2799	1	0	209.00	209.00	0.00	123.38	39.08	"fulfilled"	
73947	31789	2	1456	2	0	159.00	159.00	0.00	91.29	59.46	"fulfilled"	

No discounts on item-level in this case
*/

-- primary materialized view "mv_leakage_before_shipments_returns"
-- Execute once!

DROP MATERIALIZED VIEW northstar.mv_leakage_before_shipments_returns;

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
	SUM(quantity * sold_unit_price) AS ordered_merchandise_value, --sold_unit_price is already after line discounts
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
	b.*,
	o.order_discount_amount, -- reconcile order-level discounts here
	o.shipping_fee,
	o.order_total_amount AS net_ordered_value, -- the final agreed transaction amount per order
	CASE WHEN payment_successfull = 0 THEN o.order_total_amount ELSE 0 END AS payment_leakage_amount,
	CASE WHEN cancelled_amount > o.order_total_amount AND payment_successfull = 1 THEN o.order_total_amount
		WHEN units_cancelled > 0 AND payment_successfull = 1 THEN cancelled_amount ELSE 0 END AS cancellation_leakage_amount,
	o.order_total_amount - 
	(CASE WHEN payment_successfull = 0 THEN o.order_total_amount ELSE 0 END) - 
	(CASE WHEN cancelled_amount > o.order_total_amount 
			AND payment_successfull = 0 THEN 0
		WHEN cancelled_amount > o.order_total_amount 
			AND payment_successfull = 1 THEN o.order_total_amount
		WHEN units_cancelled > 0 AND payment_successfull = 1 THEN cancelled_amount ELSE 0 END) AS retained_amount_before_shipments_returns
FROM baselinetable b
LEFT JOIN northstar.orders o
ON b.order_id=o.order_id
);


SELECT *
FROM northstar.orders
WHERE order_id=122430

SELECT *
FROM northstar.order_items
WHERE order_id=122430

SELECT *
FROM mv_leakage_before_shipments_returns;

/*
FINAL QUERY CONSOLIDATING THE ENTIRE REVENUE FUNNEL
The materialized view - run once!

*/
DROP MATERIALIZED VIEW northstar.mv_revenue_leakage;

CREATE MATERIALIZED VIEW northstar.mv_revenue_leakage AS (
WITH shipments_reconcile AS (
SELECT
	oi.order_id,
	SUM(shi.quantity_shipped) AS quantity_shipped
FROM northstar.order_items oi
LEFT JOIN northstar.shipment_items shi
ON oi.order_item_id=shi.order_item_id
WHERE order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
)
GROUP BY oi.order_id
),

-- returns ITEM_LEVEL
returns_item_level AS (
SELECT
	r.order_id,
	ri.order_item_id,
	ri.quantity_returned,
	ri.refund_amount
FROM northstar.returns r
JOIN northstar.return_items ri
ON r.return_id=ri.return_id
WHERE r.order_id IN (
	SELECT order_id FROM northstar.mv_leakage_before_shipments_returns
		WHERE payment_successfull=1
	) --reduce to our successfully paid order population
),

-- returns ORDER LEVEL
returns_order_level AS (
SELECT
	order_id,
	SUM(quantity_returned) AS quantity_requested_to_return,
	SUM(refund_amount) AS total_actual_refund
FROM returns_item_level
GROUP BY order_id
),

matching_refunds AS (
SELECT 
	mv.*,
	COALESCE(sh.quantity_shipped, 0) AS quantity_shipped,
	COALESCE(quantity_requested_to_return, 0) AS quantity_requested_to_return,
	CASE WHEN retained_amount_before_shipments_returns < COALESCE(total_actual_refund, 0.00) THEN retained_amount_before_shipments_returns
		ELSE COALESCE(total_actual_refund, 0.00) END AS refund_amount
-- refund amounts for some orders exceed transaction amounts - likely data issue - for those cases the retained_revenue was set to 0 to avoid negative values
FROM northstar.mv_leakage_before_shipments_returns mv
LEFT JOIN shipments_reconcile sh
ON mv.order_id=sh.order_id
LEFT JOIN returns_order_level ro
ON mv.order_id=ro.order_id
)

SELECT
	*,
	retained_amount_before_shipments_returns - refund_amount AS retained_revenue
FROM matching_refunds
);


SELECT 
	SUM(ordered_merchandise_value) AS GMV,
	SUM(net_ordered_value) AS gross_revenue,
	SUM(payment_leakage_amount) AS lost_on_never_paid_orders,
	SUM(cancellation_leakage_amount) AS lost_on_cancelled,
	SUM(retained_amount_before_shipments_returns) AS retained_before_returns,
	SUM(refund_amount) AS lost_on_refunds,
	SUM(retained_revenue) AS retained_revenue
FROM northstar.mv_revenue_leakage;
/*
"gmv"	"gross_revenue"	"lost_on_never_paid_orders"	"lost_on_cancelled"	"retained_before_returns"	"lost_on_refunds"	"retained_revenue"
77281563.98	75199718.51	712161.97	3060457.83	71513741.26	6301811.22	65211930.04
*/

SELECT
    COUNT(*) AS affected_orders,
    SUM(cancellation_leakage_amount) AS duplicated_leakage
FROM northstar.mv_revenue_leakage
WHERE payment_successfull = 0
  AND cancellation_leakage_amount > 0;
-- (65	86642.55)

/* 
After fixing the inconsistency and running the updated mv:

(0	null)

"gmv"	"gross_revenue"	"lost_on_never_paid_orders"	"lost_on_cancelled"	"retained_before_returns"	"lost_on_refunds"	"retained_revenue"
77281563.98	75199718.51	712161.97	2973815.28	71513741.26	6301811.22	65211930.04
*/