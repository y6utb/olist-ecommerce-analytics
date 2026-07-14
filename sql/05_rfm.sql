-- RFM-сегментация клиентов.
--
--   R (recency)   — дней с последней покупки до "текущей даты"
--                   (за текущую дату принят максимум order_purchase_timestamp
--                   в датасете, т.к. данные исторические: 2016-2018);
--   F (frequency) — число успешных заказов клиента;
--   M (monetary)  — суммарная выручка клиента.
--
-- Баллы 1-5 через NTILE(5): 5 — лучший квинтиль.
-- Для recency порядок обратный (меньше дней = выше балл).
--
-- ВАЖНО про Olist: ~97% клиентов купили один раз, поэтому F почти не
-- дифференцирует базу — это само по себе главный бизнес-вывод (сервису
-- нечем удерживать клиентов). Сегменты строятся по R и M, F выводится
-- отдельным флагом повторного покупателя.

WITH successful_orders AS (

    SELECT
        c.customer_unique_id,
        o.order_id,
        o.order_purchase_timestamp

    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id

    WHERE o.order_status NOT IN ('canceled', 'unavailable')

),

order_revenue AS (

    SELECT
        order_id,
        SUM(payment_value) AS revenue

    FROM order_payments

    GROUP BY order_id

),

analysis_date AS (

    SELECT MAX(order_purchase_timestamp)::date AS as_of
    FROM successful_orders

),

customer_metrics AS (

    SELECT
        s.customer_unique_id,

        (SELECT as_of FROM analysis_date)
            - MAX(s.order_purchase_timestamp)::date AS recency_days,

        COUNT(DISTINCT s.order_id)                  AS frequency,

        SUM(r.revenue)                              AS monetary

    FROM successful_orders s
    JOIN order_revenue r USING (order_id)

    GROUP BY s.customer_unique_id

),

scored AS (

    SELECT
        *,

        NTILE(5) OVER (ORDER BY recency_days DESC) AS r_score,  -- меньше дней -> выше балл
        NTILE(5) OVER (ORDER BY monetary ASC)      AS m_score,

        (frequency > 1) AS is_repeat_customer

    FROM customer_metrics

)

SELECT
    customer_unique_id,
    recency_days,
    frequency,
    ROUND(monetary, 2) AS monetary,
    r_score,
    m_score,
    is_repeat_customer,

    CASE
        WHEN r_score >= 4 AND m_score >= 4 THEN 'Чемпионы'
        WHEN r_score >= 4 AND m_score <= 2 THEN 'Новые / недорогие'
        WHEN r_score <= 2 AND m_score >= 4 THEN 'Ценные под риском оттока'
        WHEN r_score <= 2 AND m_score <= 2 THEN 'Потерянные'
        ELSE 'Середина'
    END AS segment

FROM scored

ORDER BY monetary DESC;


-- Сводка по сегментам (для дашборда)

WITH successful_orders AS (

    SELECT
        c.customer_unique_id,
        o.order_id,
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

customer_metrics AS (

    SELECT
        s.customer_unique_id,
        (SELECT MAX(order_purchase_timestamp)::date FROM successful_orders)
            - MAX(s.order_purchase_timestamp)::date AS recency_days,
        COUNT(DISTINCT s.order_id) AS frequency,
        SUM(r.revenue)             AS monetary

    FROM successful_orders s
    JOIN order_revenue r USING (order_id)
    GROUP BY s.customer_unique_id

),

scored AS (

    SELECT
        *,
        NTILE(5) OVER (ORDER BY recency_days DESC) AS r_score,
        NTILE(5) OVER (ORDER BY monetary ASC)      AS m_score
    FROM customer_metrics

)

SELECT
    CASE
        WHEN r_score >= 4 AND m_score >= 4 THEN 'Чемпионы'
        WHEN r_score >= 4 AND m_score <= 2 THEN 'Новые / недорогие'
        WHEN r_score <= 2 AND m_score >= 4 THEN 'Ценные под риском оттока'
        WHEN r_score <= 2 AND m_score <= 2 THEN 'Потерянные'
        ELSE 'Середина'
    END AS segment,

    COUNT(*)                        AS customers,
    ROUND(AVG(recency_days), 0)     AS avg_recency_days,
    ROUND(AVG(monetary), 2)         AS avg_monetary,
    ROUND(SUM(monetary), 2)         AS total_revenue,
    ROUND(SUM(monetary) * 100.0 / SUM(SUM(monetary)) OVER (), 1) AS revenue_share_pct

FROM scored

GROUP BY 1

ORDER BY total_revenue DESC;
