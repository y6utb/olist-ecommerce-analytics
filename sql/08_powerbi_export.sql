-- Витрины для Power BI: оформляем как views и выгружаем в CSV.
-- Выполнять через psql из корня проекта:
--     psql -U postgres -d olist -f sql/08_powerbi_export.sql
--
-- Модель в Power BI — звезда:
--   факты:     v_orders_fact (грань: заказ), v_items_fact (грань: позиция)
--   витрины:   retention / ltv / rfm / abc / kpi — готовые агрегаты
--              для страниц с когортами и сегментами.

-- ---------------------------------------------------------------------------
-- Факт заказов: выручка, клиент, география, доставка, оценка
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_orders_fact AS
WITH order_revenue AS (
    SELECT order_id, SUM(payment_value) AS revenue
    FROM order_payments
    GROUP BY order_id
),
order_review AS (
    -- у ~0.5% заказов несколько отзывов: берём последний
    SELECT DISTINCT ON (order_id)
        order_id, review_score
    FROM order_reviews
    ORDER BY order_id, review_creation_date DESC
)
SELECT
    o.order_id,
    c.customer_unique_id,
    c.customer_state,
    o.order_status,
    o.order_purchase_timestamp::date                       AS order_date,
    DATE_TRUNC('month', o.order_purchase_timestamp)::date  AS order_month,
    r.revenue,
    rv.review_score,
    (o.order_delivered_customer_date::date
        - o.order_purchase_timestamp::date)                AS delivery_days,
    CASE
        WHEN o.order_delivered_customer_date IS NULL THEN NULL
        WHEN o.order_delivered_customer_date > o.order_estimated_delivery_date
            THEN 1 ELSE 0
    END                                                    AS is_late
FROM orders o
JOIN customers c      ON c.customer_id = o.customer_id
LEFT JOIN order_revenue r  USING (order_id)
LEFT JOIN order_review  rv USING (order_id)
WHERE o.order_status NOT IN ('canceled', 'unavailable');

-- ---------------------------------------------------------------------------
-- Факт позиций: категория (англ.), цена, доставка
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_items_fact AS
SELECT
    i.order_id,
    i.order_item_id,
    i.product_id,
    COALESCE(t.product_category_name_english,
             p.product_category_name, 'unknown')           AS category,
    i.price,
    i.freight_value,
    DATE_TRUNC('month', o.order_purchase_timestamp)::date  AS order_month
FROM order_items i
JOIN orders o ON o.order_id = i.order_id
LEFT JOIN products p             ON p.product_id = i.product_id
LEFT JOIN category_translation t ON t.product_category_name = p.product_category_name
WHERE o.order_status NOT IN ('canceled', 'unavailable');

-- ---------------------------------------------------------------------------
-- Когортное удержание (логика: sql/03_cohort_retention.sql)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_cohort_retention AS
WITH successful_orders AS (
    SELECT c.customer_unique_id,
           DATE_TRUNC('month', o.order_purchase_timestamp)::date AS order_month
    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
),
first_purchase AS (
    SELECT customer_unique_id, MIN(order_month) AS cohort_month
    FROM successful_orders
    GROUP BY customer_unique_id
),
cohort_activity AS (
    SELECT f.cohort_month,
           (EXTRACT(YEAR  FROM s.order_month) - EXTRACT(YEAR  FROM f.cohort_month)) * 12
         + (EXTRACT(MONTH FROM s.order_month) - EXTRACT(MONTH FROM f.cohort_month)) AS month_number,
           s.customer_unique_id
    FROM successful_orders s
    JOIN first_purchase f USING (customer_unique_id)
),
cohort_size AS (
    SELECT cohort_month, COUNT(*) AS cohort_customers
    FROM first_purchase
    GROUP BY cohort_month
)
SELECT a.cohort_month,
       a.month_number,
       cs.cohort_customers,
       COUNT(DISTINCT a.customer_unique_id) AS active_customers,
       ROUND(COUNT(DISTINCT a.customer_unique_id)::numeric
             / cs.cohort_customers * 100, 2) AS retention_pct
FROM cohort_activity a
JOIN cohort_size cs USING (cohort_month)
GROUP BY a.cohort_month, a.month_number, cs.cohort_customers;

-- ---------------------------------------------------------------------------
-- LTV по когортам (логика: sql/04_ltv.sql)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_ltv AS
WITH successful_orders AS (
    SELECT c.customer_unique_id, o.order_id,
           DATE_TRUNC('month', o.order_purchase_timestamp)::date AS order_month
    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
),
order_revenue AS (
    SELECT order_id, SUM(payment_value) AS revenue
    FROM order_payments GROUP BY order_id
),
first_purchase AS (
    SELECT customer_unique_id, MIN(order_month) AS cohort_month
    FROM successful_orders GROUP BY customer_unique_id
),
cohort_monthly_revenue AS (
    SELECT f.cohort_month,
           (EXTRACT(YEAR  FROM s.order_month) - EXTRACT(YEAR  FROM f.cohort_month)) * 12
         + (EXTRACT(MONTH FROM s.order_month) - EXTRACT(MONTH FROM f.cohort_month)) AS month_number,
           SUM(r.revenue) AS revenue
    FROM successful_orders s
    JOIN first_purchase f USING (customer_unique_id)
    JOIN order_revenue  r USING (order_id)
    GROUP BY 1, 2
),
cohort_size AS (
    SELECT cohort_month, COUNT(*) AS cohort_customers
    FROM first_purchase GROUP BY cohort_month
)
SELECT m.cohort_month,
       m.month_number,
       cs.cohort_customers,
       ROUND(m.revenue, 2) AS revenue,
       ROUND(SUM(m.revenue) OVER (PARTITION BY m.cohort_month
                                  ORDER BY m.month_number), 2) AS cumulative_revenue,
       ROUND(SUM(m.revenue) OVER (PARTITION BY m.cohort_month
                                  ORDER BY m.month_number)
             / cs.cohort_customers, 2) AS ltv
FROM cohort_monthly_revenue m
JOIN cohort_size cs USING (cohort_month);

-- ---------------------------------------------------------------------------
-- RFM по клиентам (логика: sql/05_rfm.sql)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_rfm AS
WITH successful_orders AS (
    SELECT c.customer_unique_id, o.order_id, o.order_purchase_timestamp
    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
),
order_revenue AS (
    SELECT order_id, SUM(payment_value) AS revenue
    FROM order_payments GROUP BY order_id
),
customer_metrics AS (
    SELECT s.customer_unique_id,
           (SELECT MAX(order_purchase_timestamp)::date FROM successful_orders)
               - MAX(s.order_purchase_timestamp)::date AS recency_days,
           COUNT(DISTINCT s.order_id) AS frequency,
           SUM(r.revenue)             AS monetary
    FROM successful_orders s
    JOIN order_revenue r USING (order_id)
    GROUP BY s.customer_unique_id
),
scored AS (
    SELECT *,
           NTILE(5) OVER (ORDER BY recency_days DESC) AS r_score,
           NTILE(5) OVER (ORDER BY monetary ASC)      AS m_score
    FROM customer_metrics
)
SELECT customer_unique_id,
       recency_days,
       frequency,
       ROUND(monetary, 2) AS monetary,
       r_score,
       m_score,
       (frequency > 1) AS is_repeat_customer,
       CASE
           WHEN r_score >= 4 AND m_score >= 4 THEN 'Чемпионы'
           WHEN r_score >= 4 AND m_score <= 2 THEN 'Новые / недорогие'
           WHEN r_score <= 2 AND m_score >= 4 THEN 'Ценные под риском оттока'
           WHEN r_score <= 2 AND m_score <= 2 THEN 'Потерянные'
           ELSE 'Середина'
       END AS segment
FROM scored;

-- ---------------------------------------------------------------------------
-- ABC по категориям (логика: sql/06_abc.sql)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_abc AS
WITH category_revenue AS (
    SELECT COALESCE(t.product_category_name_english,
                    p.product_category_name, 'unknown') AS category,
           SUM(i.price)                 AS revenue,
           COUNT(DISTINCT i.product_id) AS products,
           COUNT(*)                     AS items_sold
    FROM order_items i
    JOIN orders o ON o.order_id = i.order_id
    LEFT JOIN products p             ON p.product_id = i.product_id
    LEFT JOIN category_translation t ON t.product_category_name = p.product_category_name
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY 1
),
revenue_share AS (
    SELECT *,
           SUM(revenue) OVER (ORDER BY revenue DESC) AS cumulative_revenue,
           SUM(revenue) OVER ()                      AS total_revenue
    FROM category_revenue
)
SELECT category,
       ROUND(revenue, 2) AS revenue,
       products,
       items_sold,
       ROUND(revenue / total_revenue * 100, 2)            AS revenue_share_pct,
       ROUND(cumulative_revenue / total_revenue * 100, 2) AS cumulative_pct,
       CASE
           WHEN cumulative_revenue / total_revenue <= 0.80 THEN 'A'
           WHEN cumulative_revenue / total_revenue <= 0.95 THEN 'B'
           ELSE 'C'
       END AS abc_group
FROM revenue_share;

-- ---------------------------------------------------------------------------
-- Экспорт в CSV для Power BI (пути — от корня проекта)
-- ---------------------------------------------------------------------------
\copy (SELECT * FROM v_orders_fact)      TO 'powerbi/data/orders_fact.csv'      WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy (SELECT * FROM v_items_fact)       TO 'powerbi/data/items_fact.csv'       WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy (SELECT * FROM v_cohort_retention ORDER BY cohort_month, month_number) TO 'powerbi/data/cohort_retention.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy (SELECT * FROM v_ltv ORDER BY cohort_month, month_number)              TO 'powerbi/data/ltv.csv'              WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy (SELECT * FROM v_rfm)              TO 'powerbi/data/rfm_customers.csv'   WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy (SELECT * FROM v_abc ORDER BY revenue DESC) TO 'powerbi/data/abc_categories.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')

SELECT 'v_orders_fact' AS view_name, COUNT(*) FROM v_orders_fact
UNION ALL SELECT 'v_items_fact',       COUNT(*) FROM v_items_fact
UNION ALL SELECT 'v_cohort_retention', COUNT(*) FROM v_cohort_retention
UNION ALL SELECT 'v_ltv',              COUNT(*) FROM v_ltv
UNION ALL SELECT 'v_rfm',              COUNT(*) FROM v_rfm
UNION ALL SELECT 'v_abc',              COUNT(*) FROM v_abc;
