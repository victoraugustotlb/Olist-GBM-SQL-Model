-- SQL File que cria a target para o treinamento do modelo
WITH itens_por_pedido AS (
    SELECT
        order_id,
        COUNT(*) AS qtd_itens,
        SUM(price) AS valor_produtos,
        SUM(freight_value) AS valor_frete
    FROM olist_order_items
    GROUP BY order_id
),
avaliacao_por_pedido AS (
    SELECT
        order_id,
        MAX(review_score) AS review_score
    FROM olist_order_reviews
    GROUP BY order_id
)
SELECT
    o.order_id,
    o.order_purchase_timestamp,
    o.order_delivered_customer_date,
    o.order_estimated_delivery_date,
    i.qtd_itens,
    i.valor_produtos,
    i.valor_frete,
    CASE
        WHEN a.review_score <= 2 THEN 1
        ELSE 0
    END AS is_bad_review
FROM olist_orders o
INNER JOIN itens_por_pedido i
    ON o.order_id = i.order_id
INNER JOIN avaliacao_por_pedido a
    ON o.order_id = a.order_id
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
  AND a.review_score IS NOT NULL;

  WITH itens_por_pedido AS (
    SELECT
        order_id,
        COUNT(*) AS qtd_itens,
        SUM(price) AS valor_produtos,
        SUM(freight_value) AS valor_frete
    FROM olist_order_items
    GROUP BY order_id
),
avaliacao_por_pedido AS (
    SELECT
        order_id,
        MAX(review_score) AS review_score
    FROM olist_order_reviews
    GROUP BY order_id
),
base_pedidos AS (
    SELECT
        o.order_id,
        CASE
            WHEN a.review_score <= 2 THEN 1
            ELSE 0
        END AS is_bad_review
    FROM olist_orders o
    INNER JOIN itens_por_pedido i
        ON o.order_id = i.order_id
    INNER JOIN avaliacao_por_pedido a
        ON o.order_id = a.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND a.review_score IS NOT NULL
)
SELECT
    COUNT(*) AS total_pedidos,
    SUM(is_bad_review) AS total_bad_reviews,
    ROUND(100.0 * AVG(is_bad_review), 2) AS porcentagem_bad_review
FROM base_pedidos;