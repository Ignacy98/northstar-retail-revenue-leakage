# Northstar Retail | Where did 9.99M PLN in ordered value go?

**PostgreSQL · Python · Synthetic retail data · Data range: September 2024 – August 2025**

Across 72,876 online orders, Northstar retained **65.21M PLN** out of **75.20M PLN** in ordered value. Refunds accounted for **63.1%** of the gap. Cancellations and unpaid orders explained the remaining part.

**Which category would I investigate first?**

Hair Styling had the highest return request rate (11.10%). Laptops came fifth (10.82%). Yet Northstar refunded **16.6 times as much on laptops**.

**I’d test clearer buying guidance on two laptop models.** If that reduced “changed mind” refunds by 10% without hurting sales, Northstar would retain about **12,100 PLN** over a comparable year.

![Order value fell from 75.20M PLN to 65.21M PLN after unpaid orders, cancellations and refunds.](visuals/02_value_waterfall.png)

## Contents

[Customer journey](#customer-journey)    
[Revenue leakage](#revenue-leakage)     
[Product investigations](#product-investigations)     
[What I would test](#what-i-would-test)     
[Data and code](#data-and-code)

## Customer journey

I was going to add up the value of products left in carts. Then I checked [order 5008](sql/02-03_customer_journey_and_orders.sql).

The session showed a hair dryer that sold for 129 PLN. A second item worth **1,009 PLN** never appeared in the event history. I would have missed most of the order.

So I counted sessions to measure cart drop-off and used actual orders to measure revenue leakage.

```mermaid
flowchart TD
    S["Online sessions in the study period"] --> E["Check events in 528,972 tracked sessions"]
    S --> O["Match orders by session ID"]
    E --> C["188,629 with an add-to-cart event"]
    C --> Y["57,034 with a linked order"]
    C --> N["131,595 without a linked order"]
    O --> P["Check all payment attempts on 72,876 orders"]
    P --> F["Exclude unpaid orders and cancelled units"]
    F --> R["Check shipments and deduct refunds"]
    R --> V["65.21M PLN retained"]
```

[69.8% of cart sessions](visuals/01_session_dropoff.png) had no linked order in that session. Customers could still buy later. Another 15,842 sessions had an order ID without a recorded cart event. I kept those orders in the monetary analysis.

## Revenue leakage

I selected sessions by start date in UTC and followed returns through December 2025. The [starting amount](sql/05_shipments_returns_and_revenue.sql) includes shipping and reflects discounts.

| Reason | Value lost | Counting rule |
|---|---:|---|
| Unpaid orders | 712,161.97 PLN | No payment attempt succeeded |
| Cancellations | 2,973,815.28 PLN | Only cancelled units on paid orders |
| Refunds | 6,301,811.22 PLN | Limited to the remaining order value |
| **Total** | **9,987,788.47 PLN** | **13.28% of ordered value** |

I caught **65 unpaid orders** that also counted towards cancellations. Fixing that overlap removed **86,642.55 PLN** in double counting. The remaining paid units matched the total units shipped.

Even [payment methods](visuals/03_payment_methods.png) ranked differently depending on the question. Bank transfers had the highest unpaid rate. Cards accounted for the largest unpaid amount.

## Product investigations

![Hair Styling led on return request rate. Laptop refunds totalled 2.40M PLN compared with 145K PLN for Hair Styling.](visuals/04_category_selection.png)

Laptops accounted for 36.56% of merchandise value and 38.06% of refunds. A high total alone told me little about product quality. I compared [refund reasons](visuals/05_model_investigations.png) within each category.

| Share of refunded PLN by reason | Selected models | Rest of category |
|---|---:|---:|
| Changed mind · L127 and H169 laptops | 41.73% | 28.30% |
| Not as expected · Eco V523 hair straightener | 36.31% | 19.06% |

## What I would test

- **Laptops.** “Changed mind” accounted for 121,034 PLN in refunds on these two models. I’d test whether customers make better choices when the product page tells clearly what each laptop can and can’t handle.
- **Eco V523.** Only seven units were flagged as “not as expected”. A 10% reduction in those refunds would retain about 82 PLN. I’d keep it to a quick listing review.

For the laptop test, I’d compare “changed mind” refunds per 1,000 PLN of fulfilled sales against a control group with the same return window. I’d also track conversion. Fewer refunds mean little if fewer customers buy.

Links to SQL raw working files:

[Segmentation](sql/06_leakage_segmentation.sql)     
[Model comparisons](sql/07-08_product_investigations.sql)     
[Scenarios and recommendations](sql/09-10_scenarios_and_recommendations.sql)

## Data and code

Northstar is a fictional retailer with 19.4 million records across [27 PostgreSQL tables](schema/northstar_schema.sql). I’ve left the raw data out of this repository due to its size.

- **Charts.** Install the [dependencies](requirements.txt) with `pip install -r requirements.txt` from the repository root. Open the [notebook](visuals/11_revenue_leakage.ipynb) in Jupyter from the `visuals` folder. It uses saved SQL results.
- **SQL.** Start with [scope and data quality](sql/00-01_scope_and_data_quality.sql). The scripts contain intermediate results, updates and materialized view changes. Rerunning them requires a working copy of the database.

I spent over two months defining the metrics, writing SQL and checking the results against individual orders. ChatGPT helped me review the logic, write parts of the later SQL, build the Python charts and prepare this repository.


---


**Author:** Ignacy Sumyshyn  
[LinkedIn](https://www.linkedin.com/in/hnat-sumyshyn/)

© 2026 Ignacy Sumyshyn. All rights reserved.