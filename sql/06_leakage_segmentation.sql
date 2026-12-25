/*
Stage 6. Leakage segmentation

Where is Northstar's revenue leakage disproportionately concentrated, and which patterns deserve further investigation?
*/

-- Part 1. Segmentation of the payment leakage
-- Step 1. By payment method
WITH methods_providers AS (
	SELECT
		order_id,
		payment_method,
		provider
	FROM (
	SELECT
		order_id,
		payment_method,
		provider,
		ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY attempt_number, attempted_at_utc, payment_attempt_id) AS rn
	FROM northstar.payment_attempts
	) AS first_payment_attr
	WHERE rn = 1
	-- used the first payment attempt as the attribution rule.
)	

SELECT
	payment_method,
	COUNT(*) AS total_orders,
	SUM(CASE WHEN payment_successfull = 0 THEN 1 ELSE 0 END) AS never_paid_orders,
	ROUND(SUM(CASE WHEN payment_successfull = 0 THEN 1 ELSE 0 END)::NUMERIC / COUNT(*) * 100, 2) AS permanent_failure_rate_pct,
	SUM(payment_leakage_amount) AS payment_leakage_pln
FROM northstar.mv_revenue_leakage mv
JOIN methods_providers mp
USING (order_id)
GROUP BY payment_method;

/*
"payment_method"	"total_orders"	"never_paid_orders"	"permanent_failure_rate_pct"	"payment_leakage_pln"
"apple_pay"	5712	26	0.46	47131.77
"bank_transfer"	8652	102	1.18	103043.88
"blik"	25644	157	0.61	206141.22
"card"	19464	154	0.79	231124.14
"google_pay"	6843	31	0.45	44846.79
"pay_by_link"	6561	62	0.94	79874.17

Bank transfer was the most common payment method associated with never paid orders
*/

-- Step 2. By payment provider
WITH methods_providers AS (
	SELECT
		order_id,
		payment_method,
		provider
	FROM (
	SELECT
		order_id,
		payment_method,
		provider,
		ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY attempt_number, attempted_at_utc, payment_attempt_id) AS rn
	FROM northstar.payment_attempts
	) AS first_payment_attr
	WHERE rn = 1
	-- used the first payment attempt as the attribution rule.
)	

SELECT
	provider,
	COUNT(*) AS total_orders,
	SUM(CASE WHEN payment_successfull = 0 THEN 1 ELSE 0 END) AS never_paid_orders,
	ROUND(SUM(CASE WHEN payment_successfull = 0 THEN 1 ELSE 0 END)::NUMERIC / COUNT(*) * 100, 2) AS permanent_failure_rate_pct,
	SUM(payment_leakage_amount) AS payment_leakage_pln
FROM northstar.mv_revenue_leakage mv
JOIN methods_providers mp
USING (order_id)
GROUP BY provider;

/*
"provider"	"total_orders"	"never_paid_orders"	"permanent_failure_rate_pct"	"payment_leakage_pln"
"Adyen"	17095	113	0.66	164863.10
"PayU"	28731	210	0.73	277606.39
"Przelewy24"	24571	200	0.81	264789.83
"Stripe"	2479	9	0.36	4902.65

No outliers, but Przelewy24 tend to break more often
*/

-- Step 3. By order channel
SELECT
	order_channel,
	SUM(CASE WHEN payment_successfull = 0 THEN 1 ELSE 0 END) AS is_payment_leakage,
	SUM(CASE WHEN payment_successfull = 1 THEN 1 ELSE 0 END) AS no_payment_leakage,
	ROUND(SUM(CASE WHEN payment_successfull = 0 THEN 1 ELSE 0 END)::NUMERIC / COUNT(*) * 100, 2) AS orders_failure_rate_pct
FROM northstar.mv_revenue_leakage mv
LEFT JOIN northstar.orders o
USING (order_id)
GROUP BY order_channel
ORDER BY orders_failure_rate_pct DESC;

/*
"order_channel"	"is_payment_leakage"	"no_payment_leakage"	"orders_failure_rate_pct"
"web"	265	31188	0.84
"ios"	111	16169	0.68
"android"	156	24987	0.62

Web orders had slightly higher rate of never being paid
*/

-- Step 4. By date (year, month)
SELECT
	DATE_PART('year', started_at_utc AT TIME ZONE 'UTC') AS year,
	DATE_PART('month', started_at_utc AT TIME ZONE 'UTC') AS month,
	SUM(CASE WHEN payment_successfull = 0 THEN 1 ELSE 0 END) AS is_payment_leakage,
	SUM(CASE WHEN payment_successfull = 1 THEN 1 ELSE 0 END) AS no_payment_leakage,
	ROUND(SUM(CASE WHEN payment_successfull = 0 THEN 1 ELSE 0 END)::NUMERIC / COUNT(*) * 100, 2) AS orders_failure_rate_pct
FROM northstar.mv_revenue_leakage mv --the baseline is when the associated online session started
LEFT JOIN northstar.orders o
USING (order_id)
LEFT JOIN northstar.sessions s
USING (session_id)
GROUP BY 1, 2
ORDER BY year, month;
/*
"year"	"month"	"is_payment_leakage"	"no_payment_leakage"	"orders_failure_rate_pct"
2024	9	34	5187	0.65
2024	10	24	4645	0.51
2024	11	53	6805	0.77
2024	12	59	9313	0.63
2025	1	27	4081	0.66
2025	2	47	6468	0.72
2025	3	41	6084	0.67
2025	4	38	4822	0.78
2025	5	59	5628	1.04
2025	6	61	7452	0.81
2025	7	42	5730	0.73
2025	8	47	6129	0.76

May 2025 is an outlier here
*/

-- Part 2. Segmentation of the cancellation leakage
-- Step 0. The cancellation baseline table - RUN ONCE!
DROP MATERIALIZED VIEW IF EXISTS northstar.mv_cancellation_basetable;

CREATE MATERIALIZED VIEW northstar.mv_cancellation_basetable AS (
WITH cancelled_products_baseline AS (
SELECT
	oi.order_item_id,
	oi.order_id,
	oi.product_id,
	mv.payment_successfull,
	quantity,
	quantity_cancelled,
	product_name,
	brand_id,
	brand_name,
	prod.current_category_id,
	CASE WHEN h.category_id IS NULL THEN prod.current_category_id ELSE h.category_id END AS category_id_when_sold,
	br.is_private_label,
	sold_unit_price,
	order_channel AS sales_channel,
	ordered_at_local AS ordered_timestamp,
	s.started_at_utc AS session_start,
	o.delivery_method
FROM northstar.order_items oi
LEFT JOIN northstar.products prod
USING (product_id)
LEFT JOIN northstar.orders o
USING (order_id)
LEFT JOIN northstar.product_category_history h
ON oi.product_id=h.product_id
	AND ordered_at_local >= valid_from
	AND (
    	valid_to IS NULL
    	OR ordered_at_local <= valid_to
	)
LEFT JOIN northstar.brands br
USING (brand_id)
LEFT JOIN northstar.mv_revenue_leakage mv
USING (order_id)
LEFT JOIN northstar.sessions s
USING (session_id)
WHERE order_id IN (
SELECT
	order_id
FROM northstar.mv_revenue_leakage
)
), -- 1 row = 1 order item, filtered to our population of orders

categories_joined AS (
SELECT
	b.*,
	c3.category_name AS category_3,
	c2.category_name AS category_2,
	c1.category_name AS category_1
FROM cancelled_products_baseline b
LEFT JOIN northstar.categories c3
ON b.category_id_when_sold=c3.category_id
LEFT JOIN northstar.categories c2
ON c3.parent_category_id=c2.category_id
LEFT JOIN northstar.categories c1
ON c2.parent_category_id=c1.category_id
)

SELECT
	*
FROM categories_joined cj
);

SELECT * FROM northstar.mv_cancellation_basetable;

-- counts check
SELECT
    COUNT(*) AS rows_total,
    COUNT(DISTINCT order_item_id) AS unique_items
FROM northstar.mv_cancellation_basetable;
/*
"rows_total"	"unique_items"
168834	168834
*/

-- Step 1A. By product
SELECT 
	product_id,
	product_name,
	SUM(quantity_cancelled) AS total_cancelled,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(quantity_cancelled)::NUMERIC / SUM(quantity) * 100, 2) AS cancellation_rate_pct
FROM northstar.mv_cancellation_basetable
WHERE payment_successfull = 1
GROUP BY 1, 2
ORDER BY cancellation_rate_pct DESC
LIMIT 10;

/*
"product_id"	"product_name"	"total_cancelled"	"total_ordered"	"cancellation_rate_pct"
3650	"Duffel Bag Classic J113"	2	2	100.00
2150	"Vacuum Cleaner Edge R413"	2	2	100.00
2458	"Grooming Kit Active N109"	1	1	100.00
978	"Yoga Block Set Go P249"	1	1	100.00
4143	"Laptop Backpack Edge I354"	3	4	75.00
31	"Yoga Mat Air E310"	2	3	66.67
1227	"Smart Lamp Active E462"	2	3	66.67
1526	"Smart Bulb Plus R725"	3	5	60.00
2295	"Smart Lamp Max G378"	2	4	50.00
234	"Stretching Strap Move Z621"	1	2	50.00

Some items were sold rarely; let's restrict to at least 30 ordered units in the entire cohort
*/

SELECT 
	product_id,
	product_name,
	SUM(quantity_cancelled) AS total_cancelled,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(quantity_cancelled)::NUMERIC / SUM(quantity) * 100, 2) AS cancellation_rate_pct
FROM northstar.mv_cancellation_basetable
WHERE payment_successfull = 1
GROUP BY 1, 2
HAVING SUM(quantity)>=30
ORDER BY cancellation_rate_pct DESC
LIMIT 20;

/*
"product_id"	"product_name"	"total_cancelled"	"total_ordered"	"cancellation_rate_pct"
1738	"Trimmer Core V469"	7	36	19.44
4654	"Hair Straightener Pro Z361"	8	44	18.18
1359	"Inkjet Printer Essential G846"	7	40	17.50
3046	"Hair Straightener Prime D265"	6	35	17.14
3450	"Smart Bulb Essential R813"	7	41	17.07
4295	"Creative Blocks Compact E578"	7	44	15.91
2138	"ANC Headphones Active F869"	6	38	15.79
1036	"Smoothie Maker Smart V595"	8	51	15.69
4604	"Coffee Grinder Core B311"	5	32	15.63
283	"Yoga Mat Core W634"	5	32	15.63
2142	"Hand Blender Active J117"	7	45	15.56
944	"Bluetooth Speaker Plus H791"	9	58	15.52
4552	"Educational Puzzle Pro B187"	8	54	14.81
3887	"Bookshelf Speaker Prime M782"	5	34	14.71
4472	"Marker Set Move Z827"	5	34	14.71
2972	"Hair Straightener Urban H227"	5	35	14.29
2429	"Bookshelf Speaker Lite K836"	7	50	14.00
571	"Notebook Eco Y490"	6	44	13.64
2531	"Yoga Mat Flex I110"	5	37	13.51
1131	"City Backpack Essential M510"	5	37	13.51

Trimmer Core V469 was cancelled 7 out of 36 times (19.44%)
*/

-- Step 1B. By brand
SELECT 
	brand_name,
	SUM(quantity_cancelled) AS total_cancelled,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(quantity_cancelled)::NUMERIC / SUM(quantity) * 100, 2) AS cancellation_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_cancellation_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_cancellation_basetable
WHERE payment_successfull = 1
GROUP BY brand_name
ORDER BY cancellation_rate_pct DESC
LIMIT 10;

/*
"brand_name"	"total_cancelled"	"total_ordered"	"cancellation_rate_pct"	"perc_gmv"
"Doria Sport"	26	405	6.42	0.13
"Lento Lab"	53	898	5.90	1.22
"Tero Lab"	102	1746	5.84	0.77
"Elara Gear"	61	1065	5.73	0.37
"Nexo Co"	43	752	5.72	0.44
"Kora Co"	18	316	5.70	0.12
"Pavo Sport"	22	392	5.61	0.19
"Kivo Tech"	53	956	5.54	0.26
"Ivera Lab"	64	1164	5.50	0.41
"Corsa Gear"	66	1240	5.32	0.33

No obvious outlier
*/

-- Step 1C. By the top category
SELECT 
	category_1 AS top_category,
	SUM(quantity_cancelled) AS total_cancelled,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(quantity_cancelled)::NUMERIC / SUM(quantity) * 100, 2) AS cancellation_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_cancellation_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_cancellation_basetable
WHERE payment_successfull = 1
GROUP BY category_1
ORDER BY cancellation_rate_pct DESC;

/*
"top_category"	"total_cancelled"	"total_ordered"	"cancellation_rate_pct"	"perc_gmv"
"Fashion Accessories"	762	17484	4.36	4.89
"Home & Kitchen"	1487	34594	4.30	18.13
"Electronics"	1526	35815	4.26	45.64
"Personal Care"	1096	26346	4.16	5.79
"Sports & Outdoor"	1555	37796	4.11	8.50
"Toys & Kids"	1064	26262	4.05	3.69
"Automotive & Travel"	714	17947	3.98	6.45
"Office"	617	17002	3.63	5.97

Customers are more likely to change their mind for fashion items, but no obvious outlier
*/

-- Step 1D. By the subcategory
SELECT 
	category_2 AS subcategory,
	SUM(quantity_cancelled) AS total_cancelled,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(quantity_cancelled)::NUMERIC / SUM(quantity) * 100, 2) AS cancellation_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_cancellation_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_cancellation_basetable
WHERE payment_successfull = 1
GROUP BY category_2
ORDER BY cancellation_rate_pct DESC
LIMIT 10;

/*
"subcategory"	"total_cancelled"	"total_ordered"	"cancellation_rate_pct"	"perc_gmv"
"Audio"	817	18338	4.46	7.57
"Cookware"	372	8453	4.40	1.63
"Bags"	762	17484	4.36	4.89
"Beauty Devices"	771	17689	4.36	3.79
"Fitness"	822	18969	4.33	3.43
"Kitchen Appliances"	758	17579	4.31	8.48
"Smart Home"	382	8917	4.28	1.51
"Cycling"	378	8988	4.21	1.20
"Home Care"	357	8562	4.17	8.01
"Car Accessories"	372	9119	4.08	3.12

Audio and Cookware are topped, with the first one being more popular overall
*/

-- Step 1E. By the deepest subcategory
SELECT 
	category_3 AS subcategory,
	SUM(quantity_cancelled) AS total_cancelled,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(quantity_cancelled)::NUMERIC / SUM(quantity) * 100, 2) AS cancellation_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_cancellation_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_cancellation_basetable
WHERE payment_successfull = 1
GROUP BY category_3
ORDER BY cancellation_rate_pct DESC
LIMIT 10;

/*
"subcategory"	"total_cancelled"	"total_ordered"	"cancellation_rate_pct"	"perc_gmv"
"Speakers"	416	8662	4.80	4.10
"Backpacks"	436	9300	4.69	2.01
"Blenders"	368	8233	4.47	2.32
"Pans"	372	8453	4.40	1.63
"Hair Styling"	376	8546	4.40	2.13
"Strength Equipment"	410	9429	4.35	2.19
"Yoga"	412	9540	4.32	1.25
"Grooming"	395	9143	4.32	1.66
"Smart Lighting"	382	8917	4.28	1.51
"Bike Accessories"	378	8988	4.21	1.20

Backpacks and Speakers
*/

-- Step 2. By the sales channel
SELECT 
	sales_channel,
	SUM(quantity_cancelled) AS total_cancelled,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(quantity_cancelled)::NUMERIC / SUM(quantity) * 100, 2) AS cancellation_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_cancellation_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_cancellation_basetable
WHERE payment_successfull = 1
GROUP BY sales_channel;

/*
"sales_channel"	"total_cancelled"	"total_ordered"	"cancellation_rate_pct"	"perc_gmv"
"android"	3047	73653	4.14	33.88
"ios"	2044	47874	4.27	22.33
"web"	3730	91719	4.07	42.85

Nothing stands out
*/

-- Step 3. By time
SELECT
	DATE_PART('year', session_start AT TIME ZONE 'UTC') AS order_year,
	DATE_PART('month', session_start AT TIME ZONE 'UTC') AS order_month,
	SUM(quantity_cancelled) AS total_cancelled,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(quantity_cancelled)::NUMERIC / SUM(quantity) * 100, 2) AS cancellation_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_cancellation_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_cancellation_basetable
WHERE payment_successfull = 1
GROUP BY 1, 2
ORDER BY order_year, order_month;

/*
"order_year"	"order_month"	"total_cancelled"	"total_ordered"	"cancellation_rate_pct"	"perc_gmv"
2024	9	625	15302	4.08	7.35
2024	10	554	13703	4.04	6.61
2024	11	826	20137	4.10	10.06
2024	12	1213	27333	4.44	12.61
2025	1	507	11867	4.27	5.43
2025	2	733	19106	3.84	8.82
2025	3	601	17772	3.38	8.37
2025	4	635	14131	4.49	6.62
2025	5	671	16605	4.04	7.25
2025	6	930	22299	4.17	9.96
2025	7	753	16744	4.50	7.68
2025	8	773	18247	4.24	8.28

April 2025 and July 2025 have slightly higher rate - worth checking why
*/

-- Part 3. Segmentation of the return leakage
-- Step 0. Join return details to the item-level master table - RUN ONCE!
DROP MATERIALIZED VIEW IF EXISTS northstar.mv_order_item_basetable;

CREATE MATERIALIZED VIEW northstar.mv_order_item_basetable AS (
WITH aggregated_returns AS (
SELECT
	order_item_id,
	SUM(quantity_returned) AS quantity_return_requested,
	SUM(refund_amount) AS refund_amount_raw
FROM northstar.return_items
GROUP BY order_item_id
)

SELECT 
	b.*,
	quantity_return_requested,
	refund_amount_raw
FROM northstar.mv_cancellation_basetable b
LEFT JOIN aggregated_returns r
USING (order_item_id)
);

-- counts check
SELECT
    COUNT(*) AS rows_total,
    COUNT(DISTINCT order_item_id) AS unique_items
FROM northstar.mv_order_item_basetable;
/*
"rows_total"	"unique_items"
168834	168834
*/

SELECT * FROM northstar.mv_order_item_basetable;

-- Step 1A. By Product
SELECT 
	product_id,
	product_name,
	SUM(COALESCE(quantity_return_requested, 0)) AS total_return_requested,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(COALESCE(quantity_return_requested, 0))::NUMERIC / SUM(quantity - quantity_cancelled) * 100, 2) AS return_request_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_order_item_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_order_item_basetable
WHERE payment_successfull = 1
GROUP BY 1, 2
HAVING SUM(quantity - quantity_cancelled)>=30 --to reduce noise caused by rare products
ORDER BY return_request_rate_pct DESC
LIMIT 10;

/*
"product_id"	"product_name"	"total_return_requested"	"total_ordered"	"return_request_rate_pct"	"perc_gmv"
2811	"Stick Vacuum Smart C570"	13	32	40.63	0.01
325	"Baby Care Set Move M388"	14	39	38.89	0.00
3842	"Grooming Kit Max T917"	12	34	38.71	0.01
2404	"In-Ear Headphones Lite L811"	17	46	37.78	0.02
4780	"Hair Straightener Eco V523"	15	44	36.59	0.01
1035	"Laptop Backpack Essential U558"	20	63	32.79	0.01
3619	"Shoulder Bag Core E766"	14	44	32.56	0.02
224	"Daypack Smart P251"	12	40	30.77	0.01
1243	"Brush Head Set Pro U154"	12	42	30.00	0.01
80	"In-Ear Headphones Essential B323"	23	79	29.49	0.03

Top 5 should be investigated
*/

-- Step 1B. By brand
SELECT 
	brand_name,
	SUM(COALESCE(quantity_return_requested, 0)) AS total_return_requested,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(COALESCE(quantity_return_requested, 0))::NUMERIC / SUM(quantity - quantity_cancelled) * 100, 2) AS return_request_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_order_item_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_order_item_basetable
WHERE payment_successfull = 1
GROUP BY 1
ORDER BY return_request_rate_pct DESC
LIMIT 10;

/*
"brand_name"	"total_return_requested"	"total_ordered"	"return_request_rate_pct"	"perc_gmv"
"Pavo Tech"	65	388	17.52	0.18
"Rivo Co"	104	621	17.39	0.21
"Pavo Sport"	56	392	15.14	0.19
"Solis Lab"	83	577	15.12	0.22
"Brava Tech"	149	1064	14.65	0.26
"Orion Supply"	82	592	14.34	0.29
"Sento Tech"	139	1090	13.24	0.57
"Helio Supply"	58	462	13.03	0.61
"Solis Works"	67	537	13.01	0.12
"Lumio Gear"	150	1218	12.96	0.41

No really problematic brands, but the first two need a closer look
*/

-- Step 1C. By the top category
SELECT 
	category_1 AS top_category,
	SUM(COALESCE(quantity_return_requested, 0)) AS total_return_requested,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(COALESCE(quantity_return_requested, 0))::NUMERIC / SUM(quantity - quantity_cancelled) * 100, 2) AS return_request_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_order_item_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_order_item_basetable
WHERE payment_successfull = 1
GROUP BY 1
ORDER BY return_request_rate_pct DESC;

/*
"top_category"	"total_return_requested"	"total_ordered"	"return_request_rate_pct"	"perc_gmv"
"Fashion Accessories"	1819	17484	10.88	4.89
"Office"	1738	17002	10.61	5.97
"Personal Care"	2605	26346	10.32	5.79
"Automotive & Travel"	1771	17947	10.28	6.45
"Home & Kitchen"	3293	34594	9.95	18.13
"Electronics"	3375	35815	9.84	45.64
"Sports & Outdoor"	3502	37796	9.66	8.50
"Toys & Kids"	2401	26262	9.53	3.69

1) Electronics account for almost half of Northstar's business - improving few laptops would be beneficial - investigations in the following stages
2) Fashion makes sense - a size may not fit sometimes
*/

-- Step 1D. By the subcategory
SELECT 
	category_2 AS subcategory,
	SUM(COALESCE(quantity_return_requested, 0)) AS total_return_requested,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(COALESCE(quantity_return_requested, 0))::NUMERIC / SUM(quantity - quantity_cancelled) * 100, 2) AS return_request_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_order_item_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_order_item_basetable
WHERE payment_successfull = 1
GROUP BY 1
ORDER BY return_request_rate_pct DESC
LIMIT 10;

/*
"subcategory"	"total_return_requested"	"total_ordered"	"return_request_rate_pct"	"perc_gmv"
"Home Care"	898	8562	10.94	8.01
"Office Tech"	918	8746	10.90	5.65
"Bags"	1819	17484	10.88	4.89
"Computing"	891	8560	10.82	36.56
"Beauty Devices"	1815	17689	10.73	3.79
"Car Accessories"	919	9119	10.51	3.12
"Office Supplies"	820	8256	10.30	0.32
"Travel"	852	8828	10.04	3.33
"Outdoor"	946	9839	9.97	3.87
"Smart Home"	848	8917	9.94	1.51

Office Tech is an expensive category - same as above
*/

-- Step 1E. By the deepest subcategory
SELECT 
	category_3 AS subcategory,
	SUM(COALESCE(quantity_return_requested, 0)) AS total_return_requested,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(COALESCE(quantity_return_requested, 0))::NUMERIC / SUM(quantity - quantity_cancelled) * 100, 2) AS return_request_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_order_item_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_order_item_basetable
WHERE payment_successfull = 1
GROUP BY 1
ORDER BY return_request_rate_pct DESC
LIMIT 10;

/*
"subcategory"	"total_return_requested"	"total_ordered"	"return_request_rate_pct"	"perc_gmv"
"Hair Styling"	907	8546	11.10	2.13
"Handbags"	866	8184	11.02	2.88
"Vacuum Cleaners"	898	8562	10.94	8.01
"Printers"	918	8746	10.90	5.65
"Laptops"	891	8560	10.82	36.56
"Backpacks"	953	9300	10.75	2.01
"Car Electronics"	919	9119	10.51	3.12
"Grooming"	908	9143	10.38	1.66
"Writing"	820	8256	10.30	0.32
"Building Sets"	850	8722	10.16	1.50

And yes, Laptops are in top 5 - will be investigated
*/

-- Step 2. By the sales channel
SELECT 
	sales_channel,
	SUM(COALESCE(quantity_return_requested, 0)) AS total_return_requested,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(COALESCE(quantity_return_requested, 0))::NUMERIC / SUM(quantity - quantity_cancelled) * 100, 2) AS return_request_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_order_item_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_order_item_basetable
WHERE payment_successfull = 1
GROUP BY 1;

/*
"sales_channel"	"total_return_requested"	"total_ordered"	"return_request_rate_pct"	"perc_gmv"
"android"	7125	73653	10.09	33.88
"ios"	4652	47874	10.15	22.33
"web"	8727	91719	9.92	42.85

Nothing stands out
*/

-- Step 3. By delivery method
SELECT 
	delivery_method,
	SUM(COALESCE(quantity_return_requested, 0)) AS total_return_requested,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(COALESCE(quantity_return_requested, 0))::NUMERIC / SUM(quantity - quantity_cancelled) * 100, 2) AS return_request_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_order_item_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_order_item_basetable
WHERE payment_successfull = 1
	AND delivery_method IS NOT NULL --for fully cancelled orders, there was no delivery at all
GROUP BY delivery_method;

/*
"delivery_method"	"total_return_requested"	"total_ordered"	"return_request_rate_pct"	"perc_gmv"
"click_collect"	4124	42522	10.15	19.65
"home_delivery"	8855	91257	10.12	42.92
"parcel_locker"	7525	79467	9.86	36.49

Nothing stands out
*/

-- Step 4. By time
SELECT
	DATE_PART('year', session_start AT TIME ZONE 'UTC') AS order_year,
	DATE_PART('month', session_start AT TIME ZONE 'UTC') AS order_month,
	SUM(COALESCE(quantity_return_requested, 0)) AS total_return_requested,
	SUM(quantity) AS total_ordered,
	ROUND(SUM(COALESCE(quantity_return_requested, 0))::NUMERIC / SUM(quantity - quantity_cancelled) * 100, 2) AS return_request_rate_pct,
	ROUND(SUM(sold_unit_price * quantity)::NUMERIC /
	(SELECT SUM(sold_unit_price * quantity) FROM northstar.mv_order_item_basetable) * 100, 2) AS perc_GMV
FROM northstar.mv_order_item_basetable
WHERE payment_successfull = 1
	AND delivery_method IS NOT NULL --for fully cancelled orders, there was no delivery at all
GROUP BY 1,2
ORDER BY order_year, order_month;

/*
"order_year"	"order_month"	"total_return_requested"	"total_ordered"	"return_request_rate_pct"	"perc_gmv"
2024	9	1430	15302	9.74	7.35
2024	10	1287	13703	9.79	6.61
2024	11	1924	20137	9.96	10.06
2024	12	2747	27333	10.52	12.61
2025	1	1091	11867	9.60	5.43
2025	2	1846	19106	10.05	8.82
2025	3	1690	17772	9.84	8.37
2025	4	1281	14131	9.49	6.62
2025	5	1621	16605	10.17	7.25
2025	6	2177	22299	10.19	9.96
2025	7	1590	16744	9.94	7.68
2025	8	1820	18247	10.42	8.28

The highest overall return rate for December 2024, which is usually the busiest retail month
*/

/* 
Part 4. Monetary summaries
Step 1. Payment leakage by method and provider  
*/

WITH methods_providers AS (
	SELECT
		order_id,
		payment_method,
		provider
	FROM (
	SELECT
		order_id,
		payment_method,
		provider,
		ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY attempt_number, attempted_at_utc, payment_attempt_id) AS rn
	FROM northstar.payment_attempts
	) AS first_payment_attr
	WHERE rn = 1
	-- used the first payment attempt as the attribution rule.
)

SELECT
	payment_method,
	provider,
	COUNT(*) AS total_orders,
	SUM(CASE WHEN payment_successfull = 0 THEN 1 ELSE 0 END) AS never_paid_orders,
	ROUND(SUM(CASE WHEN payment_successfull = 0 THEN 1 ELSE 0 END)::NUMERIC / COUNT(*) * 100, 2) AS permanent_failure_rate_pct,
	SUM(payment_leakage_amount) AS payment_leakage_pln
FROM northstar.mv_revenue_leakage mv
JOIN methods_providers mp
USING (order_id)
GROUP BY 1, 2
ORDER BY payment_method, permanent_failure_rate_pct DESC;

/*
"payment_method"	"provider"	"total_orders"	"never_paid_orders"	"permanent_failure_rate_pct"	"payment_leakage_pln"
"apple_pay"	"PayU"	1648	8	0.49	4844.40
"apple_pay"	"Stripe"	1113	5	0.45	3113.62
"apple_pay"	"Adyen"	2951	13	0.44	39173.75
"bank_transfer"	"Przelewy24"	4997	63	1.26	62992.25
"bank_transfer"	"PayU"	3655	39	1.07	40051.63
"blik"	"Przelewy24"	11201	75	0.67	99364.28
"blik"	"PayU"	11561	70	0.61	99807.83
"blik"	"Adyen"	2882	12	0.42	6969.11
"card"	"Adyen"	7668	75	0.98	100823.34
"card"	"PayU"	6992	51	0.73	83948.68
"card"	"Przelewy24"	4804	28	0.58	46352.12
"google_pay"	"PayU"	1883	14	0.74	25160.86
"google_pay"	"Adyen"	3594	13	0.36	17896.90
"google_pay"	"Stripe"	1366	4	0.29	1789.03
"pay_by_link"	"Przelewy24"	3569	34	0.95	56081.18
"pay_by_link"	"PayU"	2992	28	0.94	23792.99
*/

-- Step 2. Cancellation leakage by product category

WITH baseline AS (
SELECT
	order_item_id,
	order_id,
	category_1,
	category_2,
	category_3,
	quantity,
	quantity_cancelled,
	(quantity_cancelled * sold_unit_price) AS item_raw_cancellation_value,
	SUM(quantity_cancelled * sold_unit_price) OVER (PARTITION BY order_id) AS order_raw_cancellation_value
FROM northstar.mv_cancellation_basetable
WHERE payment_successfull = 1
),

orders_cancelled_value AS (
	SELECT
		order_id,
		cancellation_leakage_amount AS order_cancellation_leakage
	FROM northstar.mv_revenue_leakage
)

SELECT
	category_1,
	category_2,
	category_3,
	SUM(quantity_cancelled) AS cancelled_units,
	SUM(quantity) AS ordered_paid_units,
	ROUND(SUM(quantity_cancelled)::NUMERIC / SUM(quantity) * 100, 2) AS cancellation_rate_pct,
	ROUND(SUM(
		order_cancellation_leakage *
		(item_raw_cancellation_value / NULLIF(order_raw_cancellation_value, 0))
	), 2) AS item_attributed_cancellation_pln,
	ROUND(SUM(
		order_cancellation_leakage *
		(item_raw_cancellation_value / NULLIF(order_raw_cancellation_value, 0))
	) / 
	(SELECT SUM(cancellation_leakage_amount) FROM northstar.mv_revenue_leakage)
	* 100, 2) AS total_cancellation_leakage_perc
	
FROM baseline
JOIN orders_cancelled_value
USING (order_id) 
GROUP BY 1,2,3
ORDER BY category_1, category_2, total_cancellation_leakage_perc DESC;

/*
"category_1"	"category_2"	"category_3"	"cancelled_units"	"ordered_paid_units"	"cancellation_rate_pct"	"item_attributed_cancellation_pln"	"total_cancellation_leakage_perc"
"Automotive & Travel"	"Car Accessories"	"Car Electronics"	372	9119	4.08	96469.96	3.24
"Automotive & Travel"	"Travel"	"Luggage"	342	8828	3.87	94987.30	3.19
"Electronics"	"Audio"	"Speakers"	416	8662	4.80	142224.52	4.78
"Electronics"	"Audio"	"Headphones"	401	9676	4.14	104535.43	3.52
"Electronics"	"Computing"	"Laptops"	327	8560	3.82	1036274.77	34.85
"Electronics"	"Smart Home"	"Smart Lighting"	382	8917	4.28	43224.14	1.45
"Fashion Accessories"	"Bags"	"Handbags"	326	8184	3.98	82302.46	2.77
"Fashion Accessories"	"Bags"	"Backpacks"	436	9300	4.69	74430.65	2.50
"Home & Kitchen"	"Cookware"	"Pans"	372	8453	4.40	54651.39	1.84
"Home & Kitchen"	"Home Care"	"Vacuum Cleaners"	357	8562	4.17	252841.82	8.50
"Home & Kitchen"	"Kitchen Appliances"	"Coffee Makers"	390	9346	4.17	190737.88	6.41
"Home & Kitchen"	"Kitchen Appliances"	"Blenders"	368	8233	4.47	78141.85	2.63
"Office"	"Office Supplies"	"Writing"	295	8256	3.57	9060.10	0.30
"Office"	"Office Tech"	"Printers"	322	8746	3.68	164538.51	5.53
"Personal Care"	"Beauty Devices"	"Hair Styling"	376	8546	4.40	70797.24	2.38
"Personal Care"	"Beauty Devices"	"Grooming"	395	9143	4.32	55241.03	1.86
"Personal Care"	"Wellness"	"Oral Care"	325	8657	3.75	57361.20	1.93
"Sports & Outdoor"	"Cycling"	"Bike Accessories"	378	8988	4.21	38075.51	1.28
"Sports & Outdoor"	"Fitness"	"Strength Equipment"	410	9429	4.35	72140.66	2.43
"Sports & Outdoor"	"Fitness"	"Yoga"	412	9540	4.32	42386.96	1.43
"Sports & Outdoor"	"Outdoor"	"Camping"	355	9839	3.61	101312.48	3.41
"Toys & Kids"	"Baby"	"Baby Accessories"	352	8817	3.99	32888.32	1.11
"Toys & Kids"	"Toys"	"Building Sets"	357	8722	4.09	46457.48	1.56
"Toys & Kids"	"Toys"	"Educational Toys"	355	8723	4.07	32733.63	1.10
*/

-- Step 3. Refund leakage by product category
WITH baseline AS (
SELECT
	order_item_id,
	order_id,
	category_1,
	category_2,
	category_3,
	quantity,
	quantity_cancelled,
	quantity_return_requested,
	(refund_amount_raw) AS item_raw_refund,
	SUM(refund_amount_raw) OVER (PARTITION BY order_id) AS order_raw_refund
FROM northstar.mv_order_item_basetable
WHERE payment_successfull = 1
),

orders_refund_value AS (
	SELECT
		order_id,
		refund_amount AS final_order_refund_leakage
	FROM northstar.mv_revenue_leakage
)

SELECT
	category_1,
	category_2,
	category_3,
	SUM(quantity_return_requested) AS refund_requested_units,
	SUM(quantity) AS ordered_paid_units,
	ROUND(SUM(COALESCE(quantity_return_requested, 0))::NUMERIC / (SUM(quantity - quantity_cancelled)) * 100, 2) AS refund_rate_pct,
	ROUND(SUM(
		final_order_refund_leakage *
		(item_raw_refund / NULLIF(order_raw_refund, 0))
	), 2) AS item_attributed_refund_pln,
	ROUND(SUM(
		final_order_refund_leakage *
		(item_raw_refund / NULLIF(order_raw_refund, 0))
	) / 
	(SELECT SUM(refund_amount) FROM northstar.mv_revenue_leakage)
	* 100, 2) AS total_refund_leakage_perc
	
FROM baseline
JOIN orders_refund_value
USING (order_id) 
GROUP BY 1,2,3
ORDER BY category_1, category_2, total_refund_leakage_perc DESC;

/*
"category_1"	"category_2"	"category_3"	"refund_requested_units"	"ordered_paid_units"	"refund_rate_pct"	"item_attributed_refund_pln"	"total_refund_leakage_perc"
"Automotive & Travel"	"Car Accessories"	"Car Electronics"	919	9119	10.51	220727.99	3.50
"Automotive & Travel"	"Travel"	"Luggage"	852	8828	10.04	205403.31	3.26
"Electronics"	"Audio"	"Speakers"	759	8662	9.20	228068.50	3.62
"Electronics"	"Audio"	"Headphones"	877	9676	9.46	189570.12	3.01
"Electronics"	"Computing"	"Laptops"	891	8560	10.82	2398539.38	38.06
"Electronics"	"Smart Home"	"Smart Lighting"	848	8917	9.94	99664.99	1.58
"Fashion Accessories"	"Bags"	"Handbags"	866	8184	11.02	193761.14	3.07
"Fashion Accessories"	"Bags"	"Backpacks"	953	9300	10.75	133488.46	2.12
"Home & Kitchen"	"Cookware"	"Pans"	755	8453	9.34	92941.24	1.47
"Home & Kitchen"	"Home Care"	"Vacuum Cleaners"	898	8562	10.94	522857.69	8.30
"Home & Kitchen"	"Kitchen Appliances"	"Coffee Makers"	880	9346	9.83	359823.68	5.71
"Home & Kitchen"	"Kitchen Appliances"	"Blenders"	760	8233	9.66	137523.00	2.18
"Office"	"Office Supplies"	"Writing"	820	8256	10.30	21184.25	0.34
"Office"	"Office Tech"	"Printers"	918	8746	10.90	388913.82	6.17
"Personal Care"	"Beauty Devices"	"Hair Styling"	907	8546	11.10	144916.62	2.30
"Personal Care"	"Beauty Devices"	"Grooming"	908	9143	10.38	106637.64	1.69
"Personal Care"	"Wellness"	"Oral Care"	790	8657	9.48	113578.17	1.80
"Sports & Outdoor"	"Cycling"	"Bike Accessories"	850	8988	9.87	75139.18	1.19
"Sports & Outdoor"	"Fitness"	"Strength Equipment"	819	9429	9.08	140291.06	2.23
"Sports & Outdoor"	"Fitness"	"Yoga"	887	9540	9.72	69620.02	1.10
"Sports & Outdoor"	"Outdoor"	"Camping"	946	9839	9.97	241811.70	3.84
"Toys & Kids"	"Baby"	"Baby Accessories"	793	8817	9.37	60595.79	0.96
"Toys & Kids"	"Toys"	"Building Sets"	850	8722	10.16	98138.56	1.56
"Toys & Kids"	"Toys"	"Educational Toys"	758	8723	9.06	58614.91	0.93
*/

/* Part 5. Significant observations - shortlist

1) Few laptops plus backpacks observe high return rate - up to investigation (also Laptops in general)

2) May 2025 had higher payment failure rate - in other words - most orders never successfully paid

3) Slightly higher cancellation rate for April 2025 and July 2025

*/
---------------------------------------------------------------------
---------------------------------------------------------------------

