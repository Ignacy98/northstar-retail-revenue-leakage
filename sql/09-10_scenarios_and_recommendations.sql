/*
Stage 9. Financial opportunity modelling
How much additional transaction value could Northstar realistically retain through targeted interventions?

| | Laptops | Hair Styling |
|---|---|---|
| Financial exposure | High | Relatively low |
| Specific actionable finding | Weaker | Stronger |
| Evidence of underlying mechanism | Inconclusive | Suggestive |
| Potential intervention | Improve purchase decision support | Review specific product listing |

-- Step 1.
Investigation A — Laptops
- Provide clearer information about intended use cases.

The detailed description of what each laptop model is capable of and its limitation would improve the change of buying exactly what customer was looking for, and potentially reduce the "changed_mind" return cases.

Limitation: The challenge here is that changed_mind is a broad reason. We have limited evidence that these interventions would influence customer behaviour.

Investigation B — Hair Styling
- Review the Eco V523 product description.

First thing I would do, and then,  if applicable, the following two:
- Improve product imagery and demonstrations.
- Clarify product specifications and limitations.

Limitation: Hypothetical recommendation. The products descriptions are out of scope of this dataset - we don't have such data.

-- Step 2.
| Scenario | Meaning | Possible reduction |
|---|---|---:|
| Conservative | Intervention produces no measurable improvement | 0% |
| Base | Modest improvement | 10% |
| Optimistic | Stronger improvement | 20% |

-- Step 3.

In the absence of historical intervention data, three illustrative scenarios were established to assess the sensitivity of retained transaction value to reductions in targeted refunds. 
The 10% base scenario represents a modelling assumption. Actual effectiveness would require experimental validation.
*/

WITH assumptions (pilot, scenario_no, scenario, reduction_pct) AS (
    VALUES
        ('Laptops L127, H169', 1, 'No effect', 0.0),
        ('Laptops L127, H169', 2, 'Base',      10.0),
        ('Laptops L127, H169', 3, 'Upside',   20.0),
        ('Hair Straightener Eco V523', 1, 'No effect', 0.0),
        ('Hair Straightener Eco V523', 2, 'Base',      10.0),
        ('Hair Straightener Eco V523', 3, 'Upside',   20.0)
),
-- Keep one row per return line. The investigation view has one row per order item.
targeted_returns AS (
    SELECT
        CASE WHEN i.category_3 = 'Laptops' THEN 'Laptops L127, H169'
             ELSE 'Hair Straightener Eco V523' END AS pilot,
        ri.quantity_returned,
        ri.refund_amount
    FROM northstar.mv_item_investigation AS i
    JOIN northstar.return_items AS ri USING (order_item_id)
    WHERE (i.category_3 = 'Laptops'
           AND i.product_id IN (2872, 1438)
           AND ri.reason_code = 'changed_mind')
       OR (i.category_3 = 'Hair Styling'
           AND i.product_id = 4780
           AND ri.reason_code = 'not_as_expected')
),
observed AS (
    SELECT pilot,
           SUM(quantity_returned) AS requested_units,
           SUM(refund_amount) AS targeted_refunds_pln
    FROM targeted_returns
    GROUP BY pilot
)
-- Initial checks against Stage 8 output
-- Laptops  | 26 requested units | 121034.28 PLN
-- Eco V523 |  7 requested units |    818.44 PLN
-- Requested units include requests with no payout. Only money enters the estimate.
SELECT
    a.pilot,
    a.scenario,
    o.requested_units,
    o.targeted_refunds_pln,
    a.reduction_pct,
    ROUND(o.targeted_refunds_pln * a.reduction_pct / 100.0, 2)
        AS additional_retained_pln
FROM assumptions AS a
LEFT JOIN observed AS o USING (pilot)
ORDER BY a.pilot DESC, a.scenario_no;

/*
"pilot"	"scenario"	"requested_units"	"targeted_refunds_pln"	"reduction_pct"	"additional_retained_pln"
"Laptops L127, H169"	"No effect"	26	121034.28	0.0	0.00
"Laptops L127, H169"	"Base"	26	121034.28	10.0	12103.43
"Laptops L127, H169"	"Upside"	26	121034.28	20.0	24206.86
"Hair Straightener Eco V523"	"No effect"	7	818.44	0.0	0.00
"Hair Straightener Eco V523"	"Base"	7	818.44	10.0	81.84
"Hair Straightener Eco V523"	"Upside"	7	818.44	20.0	163.69
*/

-- Step 4. Conclusion
/*
The laptop intervention represents the greater financial opportunity, with potential additional retained transaction value of approximately 12,100 PLN under the base scenario.
The Hair Styling investigation identified a more specific customer expectation issue, although its limited financial exposure supports only a low-cost corrective action. 
Both interventions require validation before wider implementation.

*/

/*
Stage 10. Final recommendations

| Component | Laptop intervention | Hair Styling intervention |
|---|---|---|
| Business problem | Large impact of refunds on total revenue leakage | Specific expectation mismatch after purchase |
| Recommended action | Provide clearer information about intended use cases | Review and improve the Eco V523 product description |
| Supporting evidence | disproportionally high refunded-value rate associated with the "changed_mind" reason - 42% (other laptop models - 28%) | high refunded-value rate associated with expectation-related return requests (36%), other models had 19% average |
| Estimated financial opportunity | 12103.43 PLN (10% reduction in targeted refund value - base scenario) | 81.84 PLN (10% reduction in targeted refund value - base scenario) |
| Implementation effort (Low/Medium/High) | Medium | Low |
| Confidence (Low/Medium/High) | Medium | High |
| Responsible business team | Marketing team | Marketing team |
| Success KPI | (refunded_pln / refunded_pln + retained_pln) should be lower at least by 10% in the next measurement period | return_request_rate_pct should be lower at least by 10% in the next measurement period |
| Priority | High | Medium |
*/