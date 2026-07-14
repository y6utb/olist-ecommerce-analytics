-- LTV (lifetime value) по когортам.
--
-- LTV месяца N = накопленная выручка когорты с месяца 0 по месяц N,
-- делённая на размер когорты (средняя накопленная выручка на клиента).
--
-- Выручка заказа = сумма платежей по заказу (order_payments.payment_value):
-- в неё уже входит доставка и учтены рассрочки/ваучеры.

WITH successful_orders AS (

    SELECT
        c.customer_unique_id,
        o.order_id,
        DATE_TRUNC('month', o.order_purchase_timestamp)::date AS order_month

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

first_purchase AS (

    SELECT
        customer_unique_id,
        MIN(order_month) AS cohort_month

    FROM successful_orders

    GROUP BY customer_unique_id

),

cohort_monthly_revenue AS (

    SELECT
        f.cohort_month,

        (EXTRACT(YEAR  FROM s.order_month) - EXTRACT(YEAR  FROM f.cohort_month)) * 12
      + (EXTRACT(MONTH FROM s.order_month) - EXTRACT(MONTH FROM f.cohort_month)) AS month_number,

        SUM(r.revenue) AS revenue

    FROM successful_orders s
    JOIN first_purchase f USING (customer_unique_id)
    JOIN order_revenue  r USING (order_id)

    GROUP BY 1, 2

),

cohort_size AS (

    SELECT
        cohort_month,
        COUNT(*) AS cohort_customers

    FROM first_purchase

    GROUP BY cohort_month

)

SELECT
    m.cohort_month,
    m.month_number,
    cs.cohort_customers,

    ROUND(m.revenue, 2) AS revenue,

    -- накопленная выручка когорты к месяцу N
    ROUND(
        SUM(m.revenue) OVER (
            PARTITION BY m.cohort_month
            ORDER BY m.month_number
        ),
        2
    ) AS cumulative_revenue,

    -- LTV: накопленная выручка на одного клиента когорты
    ROUND(
        SUM(m.revenue) OVER (
            PARTITION BY m.cohort_month
            ORDER BY m.month_number
        ) / cs.cohort_customers,
        2
    ) AS ltv

FROM cohort_monthly_revenue m
JOIN cohort_size cs USING (cohort_month)

ORDER BY
    m.cohort_month,
    m.month_number;
