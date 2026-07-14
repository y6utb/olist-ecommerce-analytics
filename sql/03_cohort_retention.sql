-- Когортный анализ удержания (retention) по месяцу первой покупки.
--
-- Ключевые решения:
--   * клиент = customer_unique_id (customer_id в Olist уникален для каждого
--     заказа, поэтому для повторных покупок он бесполезен);
--   * учитываются только успешные заказы (исключены canceled / unavailable);
--   * когорта = календарный месяц первой покупки клиента;
--   * retention месяца N = доля клиентов когорты, совершивших покупку
--     через N месяцев после первой.

WITH successful_orders AS (

    SELECT
        c.customer_unique_id,
        o.order_id,
        DATE_TRUNC('month', o.order_purchase_timestamp)::date AS order_month

    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id

    WHERE o.order_status NOT IN ('canceled', 'unavailable')

),

first_purchase AS (

    SELECT
        customer_unique_id,
        MIN(order_month) AS cohort_month

    FROM successful_orders

    GROUP BY customer_unique_id

),

cohort_activity AS (

    SELECT
        f.cohort_month,

        -- номер месяца жизни когорты: 0 = месяц первой покупки
        (EXTRACT(YEAR  FROM s.order_month) - EXTRACT(YEAR  FROM f.cohort_month)) * 12
      + (EXTRACT(MONTH FROM s.order_month) - EXTRACT(MONTH FROM f.cohort_month)) AS month_number,

        s.customer_unique_id

    FROM successful_orders s
    JOIN first_purchase f USING (customer_unique_id)

),

cohort_size AS (

    SELECT
        cohort_month,
        COUNT(*) AS cohort_customers

    FROM first_purchase

    GROUP BY cohort_month

)

SELECT
    a.cohort_month,
    a.month_number,

    cs.cohort_customers,

    COUNT(DISTINCT a.customer_unique_id) AS active_customers,

    ROUND(
        COUNT(DISTINCT a.customer_unique_id)::numeric
        / cs.cohort_customers * 100,
        2
    ) AS retention_pct

FROM cohort_activity a
JOIN cohort_size cs USING (cohort_month)

GROUP BY
    a.cohort_month,
    a.month_number,
    cs.cohort_customers

ORDER BY
    a.cohort_month,
    a.month_number;
