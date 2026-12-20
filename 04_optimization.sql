-- 04. Оптимизация запроса 4.1 (раздел 5.2)
-- Команды выполняются по очереди в той же базе (схема shop),
-- после 01_structure.sql и 02_data.sql.

-- 1. Индекс по дате заказа: вместо полного Seq Scan по orders — Index Scan.
CREATE INDEX ix_orders_date ON orders (order_date);

ANALYZE orders;

-- 2. Покрывающий первичный ключ order_items: quantity, unit_price, discount_pct
--    добавляются в INCLUDE — позиции читаются из самого индекса (Index Only Scan).
ALTER TABLE order_items DROP CONSTRAINT order_items_pkey;

ALTER TABLE order_items
    ADD CONSTRAINT order_items_pkey
    PRIMARY KEY (order_id, product_id)
    INCLUDE (quantity, unit_price, discount_pct);

VACUUM ANALYZE order_items;

-- 3. Оценка случайного чтения: для базы, целиком лежащей в памяти, ~1.
--    По умолчанию random_page_cost = 4 — планировщик считал индекс дороже Seq Scan.
SET random_page_cost = 1.1;

-- 4. Материализованное представление: итоги по месяцам и товарам посчитаны заранее.
--    9 200 строк (23 месяца x 400 товаров). Отменённые заказы не входят.
CREATE MATERIALIZED VIEW mv_monthly_sales AS
SELECT date_trunc('month', o.order_date)::date AS month,
       oi.product_id,
       SUM(oi.quantity) AS sold_qty,
       SUM(oi.quantity * oi.unit_price * (1 - oi.discount_pct / 100)) AS revenue
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
WHERE o.status <> 'cancelled'
GROUP BY 1, 2;

CREATE UNIQUE INDEX ux_mv_monthly_sales ON mv_monthly_sales (month, product_id);

ANALYZE mv_monthly_sales;
