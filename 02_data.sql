-- 02. Загрузка учебных данных (PostgreSQL 16)
-- Объёмы — по таблице 3.2 отчёта:
--   cities 12 | customers 5 000 | brands 10 | categories 11 | products 400
--   delivery_methods 4 | orders 100 000 | order_items 249 140
--   payments 101 794 | reviews 18 024
-- Диапазон заказов: январь 2025 – ноябрь 2026. Данные детерминированные:
-- вместо random() — хеш от номера строки, повторный запуск даёт тот же набор.
-- Запуск: psql -d shop -f 02_data.sql   (после 01_structure.sql)

SET search_path TO shop;

-- 1. Города (12) -----------------------------------------------------------
INSERT INTO cities (city_name, region) VALUES
('Екатеринбург','Свердловская область'),
('Нижний Тагил','Свердловская область'),
('Москва','Москва'),
('Санкт-Петербург','Санкт-Петербург'),
('Новосибирск','Новосибирская область'),
('Казань','Республика Татарстан'),
('Челябинск','Челябинская область'),
('Пермь','Пермский край'),
('Уфа','Республика Башкортостан'),
('Самара','Самарская область'),
('Ростов-на-Дону','Ростовская область'),
('Краснодар','Краснодарский край');

-- 2. Бренды (10) -----------------------------------------------------------
INSERT INTO brands (brand_name, country) VALUES
('Huawei','Китай'), ('Xiaomi','Китай'), ('LG','Южная Корея'),
('Samsung','Южная Корея'), ('Bosch','Германия'), ('Polaris','Россия'),
('Philips','Нидерланды'), ('Sony','Япония'), ('Panasonic','Япония'),
('Redmond','Россия');

-- 3. Категории (11): верхний уровень + вложенные ---------------------------
INSERT INTO categories (category_name, parent_id) VALUES
('Электроника', NULL),
('Бытовая техника', NULL),
('Аксессуары', NULL),
('Смартфоны', 1), ('Ноутбуки', 1), ('Телевизоры', 1),
('Кофеварки', 2), ('Пылесосы', 2),
('Наушники', 3), ('Чайники', 3), ('Зарядные устройства', 3);

-- 4. Товары (400): sku, название, категория, бренд, цена, остаток ---------
-- Детерминированный хеш от номера строки: h(n) = (n*2654435761) mod 2^32
INSERT INTO products (sku, product_name, category_id, brand_id, price, stock_qty)
SELECT
  'SKU-' || lpad(n::text, 5, '0'),
  cat_name || ' ' || b.brand_name || ' ' || n,
  cat_id,
  b.brand_id,
  round((1000 + (hashint4(n) % 90000))::numeric, 2),
  (hashint4(n + 7919) % 50)::int
FROM generate_series(1, 400) AS n
JOIN LATERAL (
  SELECT category_id,
         CASE (hashint4(n) % 8)::int
           WHEN 0 THEN 'Смартфоны' WHEN 1 THEN 'Ноутбуки' WHEN 2 THEN 'Телевизоры'
           WHEN 3 THEN 'Кофеварки' WHEN 4 THEN 'Пылесосы' WHEN 5 THEN 'Наушники'
           WHEN 6 THEN 'Чайники' ELSE 'Зарядные устройства' END AS cat_name
  FROM categories
) c ON c.category_id = (SELECT category_id FROM categories WHERE category_name = c.cat_name)
JOIN LATERAL (
  SELECT brand_id, brand_name FROM brands ORDER BY brand_id LIMIT 1 OFFSET (hashint4(n + 13) % 10)::int
) b ON true;

-- 5. Покупатели (5 000) ----------------------------------------------------
INSERT INTO customers (last_name, first_name, email, phone, city_id, registered_at)
SELECT
  'Фамилия' || n,
  'Имя' || n,
  'user' || n || '@example.ru',
  '+7' || lpad((9000000000 + (hashint4(n + 31) % 1000000000))::text, 10, '0'),
  (SELECT city_id FROM cities ORDER BY city_id LIMIT 1 OFFSET (hashint4(n + 3) % 12)::int),
  '2025-01-01'::date + (hashint4(n + 5) % 700)::int
FROM generate_series(1, 5000) AS n;

-- 6. Способы доставки (4) ---------------------------------------------------
INSERT INTO delivery_methods (method_name, base_cost) VALUES
('Экспресс-доставка', 700),
('Курьер', 400),
('Пункт выдачи', 150),
('Почта', 250);

-- 7. Заказы (100 000), даты с 2025-01 по 2026-11 ---------------------------
INSERT INTO orders (customer_id, delivery_method_id, order_date, status, delivery_cost)
SELECT
  (hashint4(n) % 5000)::int + 1,
  (hashint4(n + 11) % 4)::int + 1,
  '2025-01-01'::timestamp + (hashint4(n + 7) % 689)::int * interval '1 day',
  CASE (hashint4(n + 17) % 100)::int
    WHEN 0 THEN 'cancelled' ELSE 'delivered' END,
  round((150 + (hashint4(n + 19) % 550))::numeric, 2)
FROM generate_series(1, 100000) A
