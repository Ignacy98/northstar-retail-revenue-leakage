/*
Stage 7. Investigation selection


1) 
"category_1"	"category_2"	"category_3"	"refund_requested_units"	"ordered_paid_units"	"refund_rate_pct"	"item_attributed_refund_pln"	"total_refund_leakage_perc"
"Electronics"	"Computing"	"Laptops"	891	8560	10.82	2398539.38	38.06 (biggest revenue share)

2)
"Personal Care"	"Beauty Devices"	"Hair Styling"	907	8546	11.10	144916.62	2.30 (highest return rate)

3)
"category_1"	"category_2"	"category_3"	"cancelled_units"	"ordered_paid_units"	"cancellation_rate_pct"	"item_attributed_cancellation_pln"	"total_cancellation_leakage_perc"
"Electronics"	"Audio"	"Speakers"	416	8662	4.80	142224.52	4.78 (highest cancellation rate)

*/

/*
Stage 8. Investigation
Part 1. Why do laptop refunds represent such a large financial exposure?

Breakdown the "item_attributed_refund_pln" = 2398539.38 PLN by these:

particular laptop models?
brands?
return reasons?

*/

-- Step 1. Create a reusable investigation baseline table with item-level grain.

DROP MATERIALIZED VIEW IF EXISTS northstar.mv_item_investigation;

CREATE MATERIALIZED VIEW northstar.mv_item_investigation AS (
SELECT
    oi.*,
    (quantity - quantity_cancelled) * sold_unit_price
        AS item_surviving_value,
    SUM((quantity - quantity_cancelled) * sold_unit_price)
        OVER (PARTITION BY order_id)
        AS order_surviving_value,
    COALESCE(refund_amount_raw, 0)
        AS item_raw_refund,
    SUM(COALESCE(refund_amount_raw, 0))
        OVER (PARTITION BY order_id)
        AS order_raw_refund
FROM northstar.mv_order_item_basetable oi
WHERE payment_successfull = 1
);

-- Step 2. Refunded-value rates by laptop models

WITH item_attribution AS (
SELECT
    i.order_id,
    i.order_item_id,
    i.product_id,
    i.product_name,
    i.category_3,
    i.quantity,
    i.quantity_cancelled,
    COALESCE(i.quantity_return_requested, 0) AS quantity_return_requested,
    mv.retained_amount_before_shipments_returns * i.item_surviving_value / NULLIF(i.order_surviving_value, 0) AS item_value_before_refund,
    COALESCE(mv.refund_amount * i.item_raw_refund / NULLIF(i.order_raw_refund, 0), 0) AS item_refund
FROM northstar.mv_item_investigation i
JOIN northstar.mv_revenue_leakage mv
    USING (order_id)
)

SELECT
    product_id,
    product_name,
    SUM(quantity_return_requested) AS requested_units,
    SUM(quantity - quantity_cancelled) AS fulfilled_units,
    ROUND(SUM(item_refund), 2) AS refunded_pln,
    ROUND(SUM(item_value_before_refund - item_refund), 2) AS retained_pln,
    ROUND(100 * SUM(item_refund) / NULLIF(SUM(item_value_before_refund), 0), 2) AS refunded_value_pct
FROM item_attribution
WHERE category_3 = 'Laptops'
GROUP BY product_id, product_name
ORDER BY refunded_pln DESC
LIMIT 10;


/*
"product_id"	"product_name"	"requested_units"	"fulfilled_units"	"refunded_pln"	"retained_pln"	"refunded_value_pct"
2872	"Notebook Edge L127"	41	268	153295.25	993535.59	13.37
1438	"Ultrabook Classic H169"	28	199	136724.53	1029042.94	11.73
1520	"Laptop Pro L503"	38	254	85471.57	577289.24	12.90
2640	"Ultrabook Classic N543"	17	152	63744.11	628511.53	9.21
3116	"Ultrabook Active V155"	28	202	60998.56	479338.84	11.29
3694	"Notebook Max B841"	12	134	56219.50	661008.09	7.84
3070	"Laptop Go B253"	21	184	53964.94	514800.79	9.49
299	"Laptop Compact M326"	15	89	51630.69	277889.30	15.67
2267	"Ultrabook Smart E242"	13	102	48661.88	347365.83	12.29
3360	"Notebook Urban F183"	9	40	47490.54	164640.43	22.39

Within top 10 laptops by refunded amount, Notebook Edge L127 and Ultrabook Classic H169 generated the highest total refund amounts, whereas Notebook Urban F183 had the highest refund rate relative to retained revenue.
*/

-- Step 3. Refunded-value rates by laptop brands

WITH item_attribution AS (
SELECT
    i.order_id,
    i.order_item_id,
    i.brand_id,
    i.brand_name,
    i.category_3,
    i.quantity,
    i.quantity_cancelled,
    COALESCE(i.quantity_return_requested, 0) AS quantity_return_requested,
    mv.retained_amount_before_shipments_returns * i.item_surviving_value / NULLIF(i.order_surviving_value, 0) AS item_value_before_refund,
    COALESCE(mv.refund_amount * i.item_raw_refund / NULLIF(i.order_raw_refund, 0), 0) AS item_refund
FROM northstar.mv_item_investigation i
JOIN northstar.mv_revenue_leakage mv
    USING (order_id)
)

SELECT
    brand_id,
    brand_name,
    SUM(quantity_return_requested) AS requested_units,
    SUM(quantity - quantity_cancelled) AS fulfilled_units,
    ROUND(SUM(item_refund), 2) AS refunded_pln,
    ROUND(SUM(item_value_before_refund - item_refund), 2) AS retained_pln,
    ROUND(100 * SUM(item_refund) / NULLIF(SUM(item_value_before_refund), 0), 2) AS refunded_value_pct
FROM item_attribution
WHERE category_3 = 'Laptops'
GROUP BY brand_id, brand_name
ORDER BY refunded_pln DESC
LIMIT 10;

/*
"brand_id"	"brand_name"	"requested_units"	"fulfilled_units"	"refunded_pln"	"retained_pln"	"refunded_value_pct"
74	"Mondo Living"	43	294	158270.98	1055511.12	13.04
58	"Vero Sport"	32	230	151381.22	1130501.50	11.81
20	"Vela Lab"	48	382	138602.91	1082629.66	11.35
148	"Onda Studio"	38	254	85471.57	577289.24	12.90
62	"Brava Home"	26	202	64090.88	623479.34	9.32
73	"Mira Studio"	17	165	63744.11	657730.93	8.84
84	"Solis Gear"	13	143	62659.33	711894.24	8.09
160	"Vanto Lab"	24	214	61948.71	595895.79	9.42
175	"Vela Supply"	28	202	60998.56	479338.84	11.29
15	"Kivo Co"	19	187	57638.84	560814.25	9.32

Based on the investigation, the first three seem to be problematic - Mondo Living, Vero Sport, Vela Lab. 
*/

-- Step 4. Refunded-value rates by return reasons for Notebook Edge L127 (brand Mondo Living) and Ultrabook Classic H169 (brand Vero Sport)

WITH item_attribution AS (
SELECT
    i.order_id,
    i.order_item_id,
	i.product_id,
    i.product_name,
    i.brand_id,
    i.brand_name,
    i.category_3,
	ri.quantity_returned,
	ri.reason_code,
	ri.item_condition,
	ri.inspection_notes
FROM northstar.mv_item_investigation i
LEFT JOIN northstar.mv_revenue_leakage mv
    USING (order_id)
LEFT JOIN northstar.return_items ri
    USING (order_item_id)
WHERE product_name IN ('Notebook Edge L127', 'Ultrabook Classic H169')
	AND quantity_return_requested > 0
)

SELECT
    product_name,
	brand_name,
	reason_code,
	item_condition,
	inspection_notes,
    SUM(quantity_returned) AS requested_units
FROM item_attribution
WHERE category_3 = 'Laptops'
GROUP BY 1,2,3,4,5
ORDER BY product_name, requested_units DESC 
;

/*
"product_name"	"brand_name"	"reason_code"	"item_condition"	"inspection_notes"	"requested_units"
"Notebook Edge L127"	"Mondo Living"	"changed_mind"	"unopened"		10
"Notebook Edge L127"	"Mondo Living"	"changed_mind"	"like_new"		6
"Notebook Edge L127"	"Mondo Living"	"not_as_expected"	"unopened"		5
"Notebook Edge L127"	"Mondo Living"	"compatibility_issue"	"opened"		5
"Notebook Edge L127"	"Mondo Living"	"not_as_expected"	"like_new"		3
"Notebook Edge L127"	"Mondo Living"	"missing_parts"	"opened"	"Returned package incomplete; missing component recorded."	3
"Notebook Edge L127"	"Mondo Living"	"missing_parts"	"opened"		2
"Notebook Edge L127"	"Mondo Living"	"not_as_expected"	"used"		1
"Notebook Edge L127"	"Mondo Living"	"defective"	"defective"	"Functional defect reproduced during inspection."	1
"Notebook Edge L127"	"Mondo Living"	"defective"	"defective"	"Quality issue confirmed; item routed to supplier claim."	1
"Notebook Edge L127"	"Mondo Living"	"defective"	"defective"		1
"Notebook Edge L127"	"Mondo Living"	"duplicate_purchase"	"unopened"		1
"Notebook Edge L127"	"Mondo Living"	"duplicate_purchase"	"used"	"Visible signs of use noted during inspection."	1
"Notebook Edge L127"	"Mondo Living"	"not_as_expected"	"used"	"Visible signs of use noted during inspection."	1
"Ultrabook Classic H169"	"Vero Sport"	"changed_mind"	"unopened"		7
"Ultrabook Classic H169"	"Vero Sport"	"not_as_expected"	"unopened"		3
"Ultrabook Classic H169"	"Vero Sport"	"changed_mind"	"like_new"		2
"Ultrabook Classic H169"	"Vero Sport"	"compatibility_issue"	"opened"		2
"Ultrabook Classic H169"	"Vero Sport"	"defective"	"defective"		2
"Ultrabook Classic H169"	"Vero Sport"	"not_as_expected"	"like_new"		2
"Ultrabook Classic H169"	"Vero Sport"	"damaged_in_transit"	"damaged"	"Transport damage visible on item and outer packaging."	1
"Ultrabook Classic H169"	"Vero Sport"	"defective"	"defective"	"Quality issue confirmed; item routed to supplier claim."	1
"Ultrabook Classic H169"	"Vero Sport"	"changed_mind"	"used"		1
"Ultrabook Classic H169"	"Vero Sport"	"duplicate_purchase"	"like_new"		1
"Ultrabook Classic H169"	"Vero Sport"	"duplicate_purchase"	"unopened"		1
"Ultrabook Classic H169"	"Vero Sport"	"duplicate_purchase"	"used"		1
"Ultrabook Classic H169"	"Vero Sport"	"missing_parts"	"opened"		1
"Ultrabook Classic H169"	"Vero Sport"	"compatibility_issue"	"opened"	"Return rejected: item condition inconsistent with declared reason."	1
"Ultrabook Classic H169"	"Vero Sport"	"not_as_expected"	"used"	"Visible signs of use noted during inspection."	1
"Ultrabook Classic H169"	"Vero Sport"	"damaged_in_transit"	"damaged"	"Impact damage documented at returns desk."	1

*/


-- Step 5. Check whether those two models have disproportional compatibility or expectation issues compared with the rest of laptops

WITH return_details AS (
    SELECT
        CASE
            WHEN i.product_id IN (2872, 1438)
                THEN 'Top 2 models'
            ELSE 'Other laptops'
        END AS model_group,

        ri.reason_code,
        ri.quantity_returned,
        ri.refund_amount

    FROM northstar.mv_item_investigation i
    JOIN northstar.return_items ri
        USING (order_item_id)

    WHERE i.category_3 = 'Laptops'
),

reason_summary AS (
    SELECT
        model_group,
        reason_code,
        SUM(quantity_returned) AS requested_units,
        SUM(refund_amount) AS refunded_pln
    FROM return_details
    GROUP BY model_group, reason_code
)

SELECT
    model_group,
    reason_code,
    requested_units,

    ROUND(
        100.0 * requested_units /
        NULLIF(SUM(requested_units) OVER (
            PARTITION BY model_group
        ), 0), 2
    ) AS pct_of_requests,

    refunded_pln,

    ROUND(
        100.0 * refunded_pln /
        NULLIF(SUM(refunded_pln) OVER (
            PARTITION BY model_group
        ), 0), 2
    ) AS pct_of_refunded_value

FROM reason_summary
ORDER BY reason_code, model_group;

/*
"model_group"	"reason_code"	"requested_units"	"pct_of_requests"	"refunded_pln"	"pct_of_refunded_value"
"Other laptops"	"changed_mind"	243	29.56	596720.85	28.30
"Top 2 models"	"changed_mind"	26	37.68	121034.28	41.73
"Other laptops"	"compatibility_issue"	127	15.45	332205.54	15.75
"Top 2 models"	"compatibility_issue"	8	11.59	31621.94	10.90
"Other laptops"	"damaged_in_transit"	38	4.62	89599.61	4.25
"Top 2 models"	"damaged_in_transit"	2	2.90	12281.40	4.23
"Other laptops"	"defective"	102	12.41	268914.24	12.75
"Top 2 models"	"defective"	6	8.70	18865.15	6.50
"Other laptops"	"duplicate_purchase"	42	5.11	108566.29	5.15
"Top 2 models"	"duplicate_purchase"	5	7.25	27000.15	9.31
"Other laptops"	"missing_parts"	58	7.06	157905.26	7.49
"Top 2 models"	"missing_parts"	6	8.70	20962.80	7.23
"Other laptops"	"not_as_expected"	180	21.90	461961.07	21.91
"Top 2 models"	"not_as_expected"	16	23.19	58254.06	20.09
"Other laptops"	"wrong_item"	32	3.89	92910.55	4.41

Top 2 models have disproportionally high rate of the refunded value associated with the "changed_mind" reason of 42%, which doesn't necessarily mean something is wrong with those models.

Conclusions:
Laptop refunds represent a substantial share of Northstar's revenue leakage, primarily because laptops account for a large proportion of merchandise sales value. 
Two high-refund models showed elevated return-request rates, with changed-mind returns accounting for a disproportionately large share of refunded value. 
However, the available evidence does not establish a systemic technical or quality issue. Improving pre-purchase information may be worth testing, but its financial benefit remains uncertain.
*/

/*
Part 2. What explains the elevated Hair Styling return-request rate?

*/

-- Step 1. Refunded-value rates by Hair Styling products

WITH item_attribution AS (
SELECT
    i.order_id,
    i.order_item_id,
    i.product_id,
    i.product_name,
    i.category_3,
    i.quantity,
    i.quantity_cancelled,
    COALESCE(i.quantity_return_requested, 0) AS quantity_return_requested,
    mv.retained_amount_before_shipments_returns * i.item_surviving_value / NULLIF(i.order_surviving_value, 0) AS item_value_before_refund,
    COALESCE(mv.refund_amount * i.item_raw_refund / NULLIF(i.order_raw_refund, 0), 0) AS item_refund
FROM northstar.mv_item_investigation i
JOIN northstar.mv_revenue_leakage mv
    USING (order_id)
)

SELECT
    product_id,
    product_name,
    SUM(quantity_return_requested) AS requested_units,
    SUM(quantity - quantity_cancelled) AS fulfilled_units,
	ROUND(SUM(quantity_return_requested)::NUMERIC / NULLIF(SUM(quantity - quantity_cancelled), 0) * 100, 2) AS return_request_rate_pct,
    ROUND(SUM(item_refund), 2) AS refunded_pln,
    ROUND(SUM(item_value_before_refund - item_refund), 2) AS retained_pln,
    ROUND(100 * SUM(item_refund) / NULLIF(SUM(item_value_before_refund), 0), 2) AS refunded_value_pct
FROM item_attribution
WHERE category_3 = 'Hair Styling'
GROUP BY product_id, product_name
HAVING SUM(quantity - quantity_cancelled) > 10
ORDER BY return_request_rate_pct DESC
LIMIT 10;

/*
"product_id"	"product_name"	"requested_units"	"fulfilled_units"	"return_request_rate_pct"	"refunded_pln"	"retained_pln"	"refunded_value_pct"
4158	"Hair Dryer Smart X909"	6	16	37.50	1095.00	2351.10	31.78
4780	"Hair Straightener Eco V523"	15	41	36.59	2253.83	6414.30	26.00
83	"Hair Dryer Eco E434"	7	21	33.33	1469.18	3704.39	28.40
3911	"Hair Straightener Active K770"	14	50	28.00	3481.87	11962.26	22.54
4677	"Hair Dryer Active W312"	13	47	27.66	3004.31	9402.64	24.21
3985	"Hair Straightener Compact G808"	6	22	27.27	833.10	3292.50	20.19
3989	"Hair Dryer Air K956"	17	68	25.00	3377.77	14142.10	19.28
2595	"Hair Straightener Classic U678"	6	24	25.00	689.73	4960.19	12.21
2655	"Hair Dryer Pro C198"	38	163	23.31	4434.51	19773.46	18.32
4576	"Hair Dryer Move Z175"	6	26	23.08	1192.71	5078.52	19.02

Hair Dryer Smart X909 had both the highest return rate and the share of refunded value to total value.
*/

-- Step 2. Refunded-value rates by Hair Styling brands

WITH item_attribution AS (
SELECT
    i.order_id,
    i.order_item_id,
    i.brand_id,
    i.brand_name,
    i.category_3,
    i.quantity,
    i.quantity_cancelled,
    COALESCE(i.quantity_return_requested, 0) AS quantity_return_requested,
    mv.retained_amount_before_shipments_returns * i.item_surviving_value / NULLIF(i.order_surviving_value, 0) AS item_value_before_refund,
    COALESCE(mv.refund_amount * i.item_raw_refund / NULLIF(i.order_raw_refund, 0), 0) AS item_refund
FROM northstar.mv_item_investigation i
JOIN northstar.mv_revenue_leakage mv
    USING (order_id)
)

SELECT
    brand_id,
    brand_name,
    SUM(quantity_return_requested) AS requested_units,
    SUM(quantity - quantity_cancelled) AS fulfilled_units,
    ROUND(SUM(quantity_return_requested)::NUMERIC / NULLIF(SUM(quantity - quantity_cancelled), 0) * 100, 2) AS return_request_rate_pct,
	ROUND(SUM(item_refund), 2) AS refunded_pln,
    ROUND(SUM(item_value_before_refund - item_refund), 2) AS retained_pln,
    ROUND(100 * SUM(item_refund) / NULLIF(SUM(item_value_before_refund), 0), 2) AS refunded_value_pct
FROM item_attribution
WHERE category_3 = 'Hair Styling'
GROUP BY brand_id, brand_name
HAVING SUM(quantity - quantity_cancelled) > 10
ORDER BY return_request_rate_pct DESC
LIMIT 10;

/*
"brand_id"	"brand_name"	"requested_units"	"fulfilled_units"	"return_request_rate_pct"	"refunded_pln"	"retained_pln"	"refunded_value_pct"
121	"Ivera Works"	16	55	29.09	2402.83	9173.49	20.76
98	"Nova Living"	5	21	23.81	614.77	2377.29	20.55
66	"Garda Gear"	9	39	23.08	1227.16	4113.74	22.98
143	"Lento Living"	6	26	23.08	1192.71	5078.52	19.02
108	"Vanto Tech"	13	61	21.31	2551.85	11706.35	17.90
17	"Fenix Studio"	39	187	20.86	4552.56	22469.75	16.85
50	"Nexo Sport"	19	94	20.21	4642.90	22166.99	17.32
22	"Kora Tech"	4	22	18.18	564.54	2882.98	16.38
31	"Altair Lab"	8	45	17.78	1193.08	6679.49	15.15
47	"Arden Studio"	8	46	17.39	1207.73	10037.51	10.74

Top 3 most frequently requested to returned Hair Styling brands also have over 20% of generated revenue lost on refunds
*/

-- Step 3. Deeper dive into Hair Dryer Smart X909 (brand Doria Co) and Hair Straightener Eco V523 (brand Ivera Works)

SELECT * FROM northstar.mv_item_investigation;

WITH item_attribution AS (
SELECT
    i.order_id,
    i.order_item_id,
	i.product_id,
    i.product_name,
    i.brand_id,
    i.brand_name,
    i.category_3,
	ri.quantity_returned,
	ri.reason_code,
	ri.item_condition,
	ri.inspection_notes
FROM northstar.mv_item_investigation i
LEFT JOIN northstar.mv_revenue_leakage mv
    USING (order_id)
LEFT JOIN northstar.return_items ri
    USING (order_item_id)
WHERE product_name IN ('Hair Dryer Smart X909', 'Hair Straightener Eco V523')
	AND quantity_return_requested > 0
)

SELECT
    product_name,
	brand_name,
	reason_code,
	item_condition,
	inspection_notes,
    SUM(quantity_returned) AS requested_units
FROM item_attribution
WHERE category_3 = 'Hair Styling'
GROUP BY 1,2,3,4,5
ORDER BY product_name, requested_units DESC 
;

/*
"product_name"	"brand_name"	"reason_code"	"item_condition"	"inspection_notes"	"requested_units"
"Hair Dryer Smart X909"	"Doria Co"	"changed_mind"	"unopened"		4
"Hair Dryer Smart X909"	"Doria Co"	"not_as_expected"	"like_new"		1
"Hair Dryer Smart X909"	"Doria Co"	"defective"	"defective"	"Item failed basic functional inspection."	1
"Hair Straightener Eco V523"	"Ivera Works"	"not_as_expected"	"unopened"		4
"Hair Straightener Eco V523"	"Ivera Works"	"not_as_expected"	"like_new"		3
"Hair Straightener Eco V523"	"Ivera Works"	"duplicate_purchase"	"used"		1
"Hair Straightener Eco V523"	"Ivera Works"	"missing_parts"	"opened"	"Returned package incomplete; missing component recorded."	1
"Hair Straightener Eco V523"	"Ivera Works"	"missing_parts"	"opened"		1
"Hair Straightener Eco V523"	"Ivera Works"	"wrong_item"	"opened"		1
"Hair Straightener Eco V523"	"Ivera Works"	"changed_mind"	"like_new"		1
"Hair Straightener Eco V523"	"Ivera Works"	"compatibility_issue"	"opened"		1
"Hair Straightener Eco V523"	"Ivera Works"	"damaged_in_transit"	"damaged"		1
"Hair Straightener Eco V523"	"Ivera Works"	"defective"	"defective"		1

One defective case for Hair Dryer Smart X909, but for Hair Straightener Eco V523 the repeated pattern is observed - most likely the product didn't meet the expectations outlined in the description.
*/

-- Step 5. Check whether the Hair Straightener Eco V523 has disproportional expectation issues compared with the rest of hair styling

WITH return_details AS (
    SELECT
        CASE
            WHEN i.product_name = 'Hair Straightener Eco V523'
                THEN 'Hair Straightener Eco V523'
            ELSE 'Other hair styling'
        END AS model_group,

        ri.reason_code,
        ri.quantity_returned,
        ri.refund_amount

    FROM northstar.mv_item_investigation i
    JOIN northstar.return_items ri
        USING (order_item_id)

    WHERE i.category_3 = 'Hair Styling'
),

reason_summary AS (
    SELECT
        model_group,
        reason_code,
        SUM(quantity_returned) AS requested_units,
        SUM(refund_amount) AS refunded_pln
    FROM return_details
    GROUP BY model_group, reason_code
)

SELECT
    model_group,
    reason_code,
    requested_units,

    ROUND(
        100.0 * requested_units /
        NULLIF(SUM(requested_units) OVER (
            PARTITION BY model_group
        ), 0), 2
    ) AS pct_of_requests,

    refunded_pln,

    ROUND(
        100.0 * refunded_pln /
        NULLIF(SUM(refunded_pln) OVER (
            PARTITION BY model_group
        ), 0), 2
    ) AS pct_of_refunded_value

FROM reason_summary
ORDER BY reason_code, model_group;

/*
"model_group"	"reason_code"	"requested_units"	"pct_of_requests"	"refunded_pln"	"pct_of_refunded_value"
"Hair Straightener Eco V523"	"changed_mind"	1	6.67	184.24	8.17
"Other hair styling"	"changed_mind"	304	34.08	48605.20	34.06
"Hair Straightener Eco V523"	"compatibility_issue"	1	6.67	219.00	9.72
"Other hair styling"	"compatibility_issue"	71	7.96	11300.50	7.92
"Hair Straightener Eco V523"	"damaged_in_transit"	1	6.67	0.00	0.00
"Other hair styling"	"damaged_in_transit"	40	4.48	6799.55	4.77
"Hair Straightener Eco V523"	"defective"	1	6.67	219.00	9.72
"Other hair styling"	"defective"	170	19.06	27701.47	19.41
"Hair Straightener Eco V523"	"duplicate_purchase"	1	6.67	209.00	9.27
"Other hair styling"	"duplicate_purchase"	54	6.05	6455.68	4.52
"Hair Straightener Eco V523"	"missing_parts"	2	13.33	395.15	17.53
"Other hair styling"	"missing_parts"	58	6.50	10168.80	7.13
"Hair Straightener Eco V523"	"not_as_expected"	7	46.67	818.44	36.31
"Other hair styling"	"not_as_expected"	167	18.72	27194.42	19.06
"Hair Straightener Eco V523"	"wrong_item"	1	6.67	209.00	9.27
"Other hair styling"	"wrong_item"	28	3.14	4459.48	3.13

Conclusion: 
Hair Straightener Eco V523 exhibited a disproportionately high concentration of expectation-related return requests (46.67% versus 18.72% for other Hair Styling products). 
This reason accounted for 36.31% of the model's refunded value. 
The model also generated approximately 94% of its brand's Hair Styling refunds. 
Reviewing product descriptions, imagery and specifications could be a low-cost intervention, although the limited sample and modest financial exposure warrant caution.
*/