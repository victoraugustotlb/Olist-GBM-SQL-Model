-- Active: 1795920318564@@127.0.0.1@5432@olist 

--Esses Blocos abaixo criam as tabelas dentro da database olist, junto com as colunas e tipos de dados que essas colunas possuem nas tabelas
CREATE TABLE IF NOT EXISTS olist_orders (
    order_id TEXT,
    customer_id TEXT,
    order_status TEXT,
    order_purchase_timestamp TIMESTAMP,
    order_approved_at TIMESTAMP,
    order_delivered_carrier_date TIMESTAMP,
    order_delivered_customer_date TIMESTAMP,
    order_estimated_delivery_date TIMESTAMP
);

CREATE TABLE IF NOT EXISTS olist_order_items (
    order_id TEXT,
    order_item_id INTEGER,
    product_id TEXT,
    seller_id TEXT,
    shipping_limit_date TIMESTAMP,
    price NUMERIC(10, 2),
    freight_value NUMERIC(10, 2)
);

CREATE TABLE IF NOT EXISTS olist_order_reviews (
    review_id TEXT,
    order_id TEXT,
    review_score INTEGER,
    review_comment_title TEXT,
    review_comment_message TEXT,
    review_creation_date TIMESTAMP,
    review_answer_timestamp TIMESTAMP
);

CREATE TABLE IF NOT EXISTS olist_customers (
    customer_id VARCHAR(50) PRIMARY KEY,
    customer_unique_id VARCHAR(50),
    customer_zip_code_prefix VARCHAR(10),
    customer_city VARCHAR(100),
    customer_state VARCHAR(2)
);

CREATE TABLE IF NOT EXISTS olist_sellers (
    seller_id VARCHAR(50) PRIMARY KEY,
    seller_zip_code_prefix VARCHAR(10),
    seller_city VARCHAR(100),
    seller_state VARCHAR(2)
);

CREATE TABLE IF NOT EXISTS olist_products (
    product_id VARCHAR(50) PRIMARY KEY,
    product_category_name VARCHAR(100),
    product_name_lenght NUMERIC,
    product_description_lenght NUMERIC,
    product_photos_qty NUMERIC,
    product_weight_g NUMERIC,
    product_length_cm NUMERIC,
    product_height_cm NUMERIC,
    product_width_cm NUMERIC
);

SELECT table_name FROM information_schema.tables WHERE table_schema = 'public'; --Aqui ele confirma se as tabelas foram criadas corretamente 

--Esse bloco inteiro abaixo retorna a quantidade de linhas de cada uma das tabelas dentro da database Olist 
SELECT
    (SELECT COUNT(*) FROM olist_orders) AS qtd_orders,
    (SELECT COUNT(*) FROM olist_order_items) AS qtd_items,
    (SELECT COUNT(*) FROM olist_order_reviews) AS qtd_reviews; 
    SELECT COUNT(*) FROM olist_customers;
    SELECT COUNT(*) FROM olist_sellers;