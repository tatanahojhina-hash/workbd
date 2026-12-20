-- 03. Запросы к базе данных (раздел 4)
-- Порядок запуска: 01_structure.sql -> 02_data.sql -> этот файл.
-- Схема shop должна быть в search_path (её ставит 01_structure.sql).

-- 4.1 Запрос с общими табличными выражениями
-- Товары, принёсшие в ноябре 2026 больше средней выручки по своей категории.
WITH product_sales AS (
    SELECT oi.product_id,
           SUM(oi.quantity) AS sold_qty,
           SUM(oi.quantity * oi.unit_price * (1 - oi.discount_pct / 100)) AS revenue
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    WHERE o.order_date >= TIMESTAMP '2026-11-01'
      AND o.order_date <  TIMESTAMP '2026-12-01'
      AND o.status <> 'cancelled'
    GROUP BY oi.product_id
),
category_avg AS (
    SELECT p.category_id,
           AVG(ps.revenue) AS avg_revenue
    FROM product_sales ps
    JOIN products p ON p.product_id = ps.product_id
    GROUP BY p.category_id
)
SELECT p.product_name,
       c.category_name,
       ps.sold_qty,
       ROUND(ps.revenue, 2) AS revenue,
       ROUND(ca.avg_revenue, 2) AS category_avg,
       ROUND(ps.revenue / ca.avg_revenue, 2) AS ratio
FROM product_sales ps
JOIN products p       ON p.product_id = ps.product_id
JOIN categories c     ON c.category_id = p.category_id
JOIN category_avg ca  ON ca.category_id = p.category_id
WHERE ps.revenue > ca.avg_revenue
ORDER BY ps.revenue DESC
LIMIT 10;

-- 4.2 Запрос с внутренним и внешним соединением
-- Новые заказы за 30 ноября 2026: покупатель, город, доставка, сумма, состояние оплаты.
SELECT o.order_id,
       cu.last_name || ' ' || cu.first_name AS customer,
       ci.city_name,
       dm.method_name AS delivery,
       SUM(oi.quantity) AS items_qty,
       ROUND(SUM(oi.quantity * oi.unit_price * (1 - oi.discount_pct / 100)), 2)
           + o.delivery_cost AS order_total,
       COALESCE(p.method, '-') AS pay_method,
       CASE WHEN p.payment_id IS NULL THEN 'не оплачен'
            ELSE 'оплачен' END AS pay_state
FROM orders o
INNER JOIN customers cu        ON cu.customer_id = o.customer_id
INNER JOIN cities ci           ON ci.city_id = cu.city_id
INNER JOIN delivery_methods dm ON dm.delivery_method_id = o.delivery_method_id
INNER JOIN order_items oi      ON oi.order_id = o.order_id
LEFT JOIN payments p           ON p.order_id = o.order_id AND p.status = 'paid'
WHERE o.order_date >= TIMESTAMP '2026-11-30'
  AND o.order_date <  TIMESTAMP '2026-12-01'
  AND o.status = 'new'
GROUP BY o.order_id, cu.customer_id, ci.city_id, dm.delivery_method_id, p.payment_id
ORDER BY (p.payment_id IS NOT NULL), order_total DESC;

-- 4.3 Запрос с оконными функциями
-- По месяцам 2026: выручка категории, место, доля, прирост, накопленный итог, среднее за 3 месяца.
WITH monthly AS (
    SELECT date_trunc('month', o.order_date)::date AS month,
           c.category_name,
           SUM(oi.quantity * oi.unit_price * (1 - oi.discount_pct / 100)) AS revenue
    FROM orders o
    JOIN order_items oi ON oi.order_id = o.order_id
    JOIN products p     ON p.product_id = oi.product_id
    JOIN categories c   ON c.category_id = p.category_id
    WHERE o.order_date >= TIMESTAMP '2026-01-01'
      AND o.status <> 'cancelled'
    GROUP BY 1, 2
)
SELECT to_char(month, 'MM.YYYY') AS month,
       category_name,
       ROUND(revenue) AS revenue,
       RANK() OVER (PARTITION BY month ORDER BY revenue DESC) AS place,
       ROUND(100 * revenue / SUM(revenue) OVER (PARTITION BY month), 1) AS share_pct,
       ROUND(100 * (revenue / LAG(revenue) OVER w - 1), 1) AS growth_pct,
       ROUND(SUM(revenue) OVER w) AS running_total,
       ROUND(AVG(revenue) OVER (PARTITION BY category_name ORDER BY month
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)) AS avg_3m
FROM monthly
WINDOW w AS (PARTITION BY category_name ORDER BY month)
ORDER BY category_name, monthly.month;
