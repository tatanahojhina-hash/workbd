-- 01. Структура базы данных интернет-магазина (PostgreSQL 12+)
DROP SCHEMA IF EXISTS shop CASCADE;
CREATE SCHEMA shop;
SET search_path TO shop;

-- Города доставки
CREATE TABLE cities (
    city_id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    city_name  varchar(60) NOT NULL,
    region     varchar(80) NOT NULL,
    UNIQUE (city_name, region)
);

-- Покупатели
CREATE TABLE customers (
    customer_id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    last_name      varchar(50)  NOT NULL,
    first_name     varchar(50)  NOT NULL,
    email          varchar(120) NOT NULL UNIQUE
                   CHECK (email LIKE '%_@_%._%'),
    phone          varchar(16)  UNIQUE
                   CHECK (phone ~ '^\+7[0-9]{10}$'),
    city_id        integer      NOT NULL REFERENCES cities,
    registered_at  date         NOT NULL DEFAULT CURRENT_DATE
);

-- Бренды
CREATE TABLE brands (
    brand_id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    brand_name  varchar(60) NOT NULL UNIQUE,
    country     varchar(60) NOT NULL
);

-- Категории: parent_id ссылается на эту же таблицу
CREATE TABLE categories (
    category_id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    category_name  varchar(60) NOT NULL UNIQUE,
    parent_id      integer REFERENCES categories,
    CHECK (parent_id <> category_id)
);

-- Товары
CREATE TABLE products (
    product_id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    sku           varchar(12)   NOT NULL UNIQUE,
    product_name  varchar(120)  NOT NULL,
    category_id   integer       NOT NULL REFERENCES categories,
    brand_id      integer       NOT NULL REFERENCES brands,
    price         numeric(10,2) NOT NULL CHECK (price > 0),
    stock_qty     integer       NOT NULL DEFAULT 0 CHECK (stock_qty >= 0)
);

-- Способы доставки
CREATE TABLE delivery_methods (
    delivery_method_id  integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    method_name         varchar(40)  NOT NULL UNIQUE,
    base_cost           numeric(8,2) NOT NULL CHECK (base_cost >= 0)
);

-- Заказы
CREATE TABLE orders (
    order_id            integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_id         integer      NOT NULL REFERENCES customers,
    delivery_method_id  integer      NOT NULL REFERENCES delivery_methods,
    order_date          timestamp    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status              varchar(10)  NOT NULL DEFAULT 'new'
                        CHECK (status IN
                        ('new', 'shipped', 'delivered', 'cancelled')),
    delivery_cost       numeric(8,2) NOT NULL CHECK (delivery_cost >= 0)
);

-- Индекс для внешнего ключа: PostgreSQL не создаёт его сам,
-- а он нужен для поиска заказов покупателя (в том числе триггеру ниже)
CREATE INDEX ix_orders_customer ON orders (customer_id);

-- Позиции заказа
CREATE TABLE order_items (
    order_id      integer       NOT NULL REFERENCES orders ON DELETE CASCADE,
    product_id    integer       NOT NULL REFERENCES products,
    quantity      integer       NOT NULL CHECK (quantity > 0),
    unit_price    numeric(10,2) NOT NULL CHECK (unit_price > 0),
    discount_pct  numeric(4,1)  NOT NULL DEFAULT 0
                  CHECK (discount_pct BETWEEN 0 AND 90),
    PRIMARY KEY (order_id, product_id)
);

-- Платежи
CREATE TABLE payments (
    payment_id  integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id    integer       NOT NULL REFERENCES orders,
    method      varchar(10)   NOT NULL CHECK (method IN ('card', 'sbp', 'cash')),
    status      varchar(10)   NOT NULL CHECK (status IN
                ('paid', 'failed', 'refunded')),
    amount      numeric(12,2) NOT NULL CHECK (amount > 0),
    created_at  timestamp     NOT NULL DEFAULT CURRENT_TIMESTAMP
);
-- У заказа может быть несколько попыток оплаты, но успешная только одна
CREATE UNIQUE INDEX uq_payments_one_paid ON payments (order_id)
    WHERE status = 'paid';

-- Отзывы: один покупатель пишет о товаре один отзыв
CREATE TABLE reviews (
    review_id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id   integer  NOT NULL REFERENCES products,
    customer_id  integer  NOT NULL REFERENCES customers,
    rating       smallint NOT NULL CHECK (rating BETWEEN 1 AND 5),
    review_text  text,
    created_at   date     NOT NULL DEFAULT CURRENT_DATE,
    UNIQUE (product_id, customer_id)
);

-- Отзыв принимается только от того, кто получил этот товар
CREATE FUNCTION check_review_purchase() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM shop.orders o
        JOIN shop.order_items oi ON oi.order_id = o.order_id
        WHERE o.customer_id = NEW.customer_id
          AND oi.product_id = NEW.product_id
          AND o.status = 'delivered'
    ) THEN
        RAISE EXCEPTION 'Покупатель % не получал товар %',
            NEW.customer_id, NEW.product_id;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_review_purchase
    BEFORE INSERT OR UPDATE ON reviews
    FOR EACH ROW EXECUTE FUNCTION check_review_purchase();
