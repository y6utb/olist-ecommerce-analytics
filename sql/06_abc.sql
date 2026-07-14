-- ABC-анализ товарных категорий по выручке.
--
-- Выручка категории = сумма price по позициям заказов (без доставки,
-- чтобы сравнивать именно товарную выручку категорий).
-- Группы: A — накопленно до 80% выручки, B — до 95%, C — остальное.

WITH category_revenue AS (

    SELECT
        COALESCE(t.product_category_name_english,
                 p.product_category_name,
                 'unknown')            AS category,

        SUM(i.price)                   AS revenue,
        COUNT(DISTINCT i.product_id)   AS products,
        COUNT(*)                       AS items_sold

    FROM order_items i
    JOIN orders  o ON o.order_id = i.order_id
    LEFT JOIN products p             ON p.product_id = i.product_id
    LEFT JOIN category_translation t ON t.product_category_name = p.product_category_name

    WHERE o.order_status NOT IN ('canceled', 'unavailable')

    GROUP BY 1

),

revenue_share AS (

    SELECT
        *,

        SUM(revenue) OVER (ORDER BY revenue DESC) AS cumulative_revenue,
        SUM(revenue) OVER ()                      AS total_revenue

    FROM category_revenue

)

SELECT
    category,
    ROUND(revenue, 2)  AS revenue,
    products,
    items_sold,

    ROUND(revenue / total_revenue * 100, 2)            AS revenue_share_pct,
    ROUND(cumulative_revenue / total_revenue * 100, 2) AS cumulative_pct,

    CASE
        WHEN cumulative_revenue / total_revenue <= 0.80 THEN 'A'
        WHEN cumulative_revenue / total_revenue <= 0.95 THEN 'B'
        ELSE 'C'
    END AS abc_group

FROM revenue_share

ORDER BY revenue DESC;
