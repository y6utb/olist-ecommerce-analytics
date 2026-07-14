-- Ключевые KPI магазина: динамика по месяцам, средний чек,
-- повторные покупки, скорость доставки.

-- 1. Помесячная динамика: заказы, выручка, средний чек, новые клиенты

WITH successful_orders AS (

    SELECT
        c.customer_unique_id,
        o.order_id,
        DATE_TRUNC('month', o.order_purchase_timestamp)::date AS order_month,
        o.order_purchase_timestamp

    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id

    WHERE o.order_status NOT IN ('canceled', 'unavailable')

),

order_revenue AS (

    SELECT order_id, SUM(payment_value) AS revenue
    FROM order_payments
    GROUP BY order_id

),

first_purchase AS (

    SELECT
        customer_unique_id,
        MIN(order_month) AS cohort_month

    FROM successful_orders
    GROUP BY customer_unique_id

)

SELECT
    s.order_month,

    COUNT(DISTINCT s.order_id)            AS orders,
    COUNT(DISTINCT s.customer_unique_id)  AS customers,

    ROUND(SUM(r.revenue), 2)              AS revenue,

    -- средний чек
    ROUND(SUM(r.revenue) / COUNT(DISTINCT s.order_id), 2) AS avg_order_value,

    -- новые клиенты месяца (первая покупка в этом месяце)
    COUNT(DISTINCT s.customer_unique_id)
        FILTER (WHERE f.cohort_month = s.order_month)      AS new_customers,

    -- заказы от повторных клиентов
    COUNT(DISTINCT s.order_id)
        FILTER (WHERE f.cohort_month < s.order_month)      AS repeat_orders

FROM successful_orders s
JOIN order_revenue r USING (order_id)
JOIN first_purchase f USING (customer_unique_id)

GROUP BY s.order_month

ORDER BY s.order_month;


-- 2. Повторные покупки: сводка по базе клиентов

WITH successful_orders AS (

    SELECT
        c.customer_unique_id,
        o.order_id

    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id

    WHERE o.order_status NOT IN ('canceled', 'unavailable')

),

orders_per_customer AS (

    SELECT
        customer_unique_id,
        COUNT(DISTINCT order_id) AS orders_count

    FROM successful_orders
    GROUP BY customer_unique_id

)

SELECT
    COUNT(*)                                            AS total_customers,
    COUNT(*) FILTER (WHERE orders_count > 1)            AS repeat_customers,

    ROUND(
        COUNT(*) FILTER (WHERE orders_count > 1) * 100.0 / COUNT(*),
        2
    )                                                   AS repeat_rate_pct,

    ROUND(AVG(orders_count), 3)                         AS avg_orders_per_customer

FROM orders_per_customer;


-- 3. Доставка: фактический срок vs обещанный, связь с оценкой отзыва

SELECT
    r.review_score,

    COUNT(*) AS orders,

    ROUND(AVG(
        EXTRACT(EPOCH FROM (o.order_delivered_customer_date
                            - o.order_purchase_timestamp)) / 86400
    )::numeric, 1) AS avg_delivery_days,

    ROUND(AVG(
        EXTRACT(EPOCH FROM (o.order_delivered_customer_date
                            - o.order_estimated_delivery_date)) / 86400
    )::numeric, 1) AS avg_days_vs_promise,   -- >0 = опоздали

    ROUND(
        COUNT(*) FILTER (
            WHERE o.order_delivered_customer_date > o.order_estimated_delivery_date
        ) * 100.0 / COUNT(*),
        1
    ) AS late_delivery_pct

FROM orders o
JOIN order_reviews r ON r.order_id = o.order_id

WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL

GROUP BY r.review_score

ORDER BY r.review_score;
