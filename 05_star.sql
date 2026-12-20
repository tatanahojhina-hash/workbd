-- 05. Схема «звезда»: витрина продаж (приложение Б)
-- Выполняется после 01_structure.sql и 02_data.sql (нужны заполненные shop.*).

DROP SCHEMA IF EXISTS dw CASCADE;

CREATE SCHEMA dw;

SET search_path TO dw;

-- Измерение «Время»: ключ вида 20261130
CREATE TABLE dim_date (
    date_key integer PRIMARY KEY,
    full_date date NOT NULL UNIQUE,
    day_of_week smallint NOT NULL CHECK (day_of_week BETWEEN 1 AND 7),
    month_num smallint NOT NULL CHECK (month_num BETWEEN 1 AND 12),
    month_name varchar(10) NOT NULL,
    quarter_num smallint NOT NULL CHECK (quarter_num BETWEEN 1 AND 4),
    year_num smallint NOT NULL,
    is_weekend boolean NOT NULL
);

-- Измерение «Покупатель» вместе с городом и регионом
CREATE TABLE dim_customer (
    customer_key integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id integer NOT NULL UNIQUE,
    full_name varchar(101) NOT NULL,
    city_name varchar(60) NOT NULL,
    region varchar(80) NOT NULL,
    registered_at date NOT NULL
);

-- Измерение «Товар» вместе с категорией, группой и брендом
CREATE TABLE dim_product (
    product_key integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id integer NOT NULL UNIQUE,
    sku varchar(12) NOT NULL,
    product_name varchar(120) NOT NULL,
    category_name varchar(60) NOT NULL,
    group_name varchar(60) NOT NULL,
    brand_name varchar(60) NOT NULL,
    brand_country varchar(60) NOT NULL
);

-- Измерение «Доставка»
CREATE TABLE dim_delivery (
    delivery_key integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    delivery_method_id integer NOT NULL UNIQUE,
    method_name varchar(40) NOT NULL
);

-- Факты: одна строка = один товар в одном заказе
CREATE TABLE fact_sales (
    order_id integer NOT NULL,
    product_key integer NOT NULL REFERENCES dim_product,
    date_key integer NOT NULL REFERENCES dim_date,
    customer_key integer NOT NULL REFERENCES dim_customer,
    delivery_key integer NOT NULL REFERENCES dim_delivery,
    quantity integer NOT NULL CHECK (quantity > 0),
    gross_amount numeric(12,2) NOT NULL,
    discount_amount numeric(12,2) NOT NULL,
    net_amount numeric(12,2) NOT NULL,
    PRIMARY KEY (order_id, product_key),
    CHECK (net_amount = gross_amount - discount_amount)
);

-- Загрузка измерений (сначала они: фактам нужны их ключи)

INSERT INTO dim_date
SELECT to_char(d, 'YYYYMMDD')::int, d::date,
       EXTRACT(isodow FROM d), EXTRACT(month FROM d),
       (ARRAY['Январь','Февраль','Март','Апрель','Май','Июнь',
              'Июль','Август','Сентябрь','Октябрь','Ноябрь','Декабрь'])
           [EXTRACT(month FROM d)::int],
       EXTRACT(quarter FROM d), EXTRACT(year FROM d),
       EXTRACT(isodow FROM d) IN (6, 7)
FROM generate_series(TIMESTAMP '2025-01-01', TIMESTAMP '2026-12-31',
                     INTERVAL '1 day') AS d;

INSERT INTO dim_customer (customer_id, full_name, city_name, region, registered_at)
SELECT cu.customer_id, cu.last_name || ' ' || cu.first_name,
       ci.city_name, ci.region, cu.registered_at
FROM shop.customers cu
JOIN shop.cities ci ON ci.city_id = cu.city_id
ORDER BY cu.customer_id;

INSERT INTO dim_product (product_id, sku, product_name, category_name,
                         group_name, brand_name, brand_country)
SELECT p.product_id, p.sku, p.product_name, c.category_name,
       COALESCE(g.category_name, c.category_name), b.brand_name, b.country
FROM shop.products p
JOIN shop.categories c ON c.category_id = p.category_id
LEFT JOIN shop.categories g ON g.category_id = c.parent_id
JOIN shop.brands b ON b.brand_id = p.brand_id
ORDER BY p.product_id;

INSERT INTO dim_delivery (delivery_method_id, method_name)
SELECT delivery_method_id, method_name FROM shop.delivery_methods
ORDER BY delivery_method_id;

-- Загрузка фактов: отменённые заказы в продажи не входят
INSERT INTO fact_sales
SELECT o.order_id, dp.product_key, to_char(o.order_date, 'YYYYMMDD')::int,
       dc.customer_key, dd.delivery_key, oi.quantity,
       oi.quantity * oi.unit_price,
       ROUND(oi.quantity * oi.unit_
