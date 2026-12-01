-- SQL File de auditoria
WITH avaliacao_por_pedido AS (
    SELECT
        order_id,
        MAX(review_score) AS review_score
    FROM olist_order_reviews
    GROUP BY order_id
),
pedidos_vendedor AS (
    SELECT DISTINCT
        oi.order_id,
        oi.seller_id,
        o.order_purchase_timestamp,
        CASE WHEN o.order_delivered_customer_date > o.order_estimated_delivery_date THEN 1 ELSE 0 END AS atrasou_entrega,
        CASE WHEN a.review_score <= 2 THEN 1 ELSE 0 END AS is_bad_review
    FROM olist_order_items oi
    INNER JOIN olist_orders o
        ON oi.order_id = o.order_id
    LEFT JOIN avaliacao_por_pedido a
        ON oi.order_id = a.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND a.review_score IS NOT NULL
),
historico_vendedor AS (
    SELECT
        order_id,
        seller_id,
        COUNT(*) OVER (
            PARTITION BY seller_id
            ORDER BY order_purchase_timestamp, order_id
            ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
        ) AS qtd_pedidos_anteriores_vendedor,
        AVG(is_bad_review::numeric) OVER (
            PARTITION BY seller_id
            ORDER BY order_purchase_timestamp, order_id
            ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
        ) AS taxa_ruim_anterior_vendedor,
        AVG(atrasou_entrega::numeric) OVER (
            PARTITION BY seller_id
            ORDER BY order_purchase_timestamp, order_id
            ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
        ) AS taxa_atraso_anterior_vendedor
    FROM pedidos_vendedor
),
historico_por_pedido AS (
    SELECT
        order_id,
        MAX(qtd_pedidos_anteriores_vendedor) AS qtd_pedidos_anteriores_vendedor,
        ROUND(AVG(taxa_ruim_anterior_vendedor)::numeric, 4) AS taxa_ruim_anterior_vendedor,
        ROUND(AVG(taxa_atraso_anterior_vendedor)::numeric, 4) AS taxa_atraso_anterior_vendedor
    FROM historico_vendedor
    GROUP BY order_id
)
-- A auditoria começa aqui:
SELECT
    COUNT(*) AS total_pedidos,
    COUNT(DISTINCT order_id) AS pedidos_unicos,
    COUNT(*) FILTER (WHERE qtd_pedidos_anteriores_vendedor = 0) AS sem_historico_previo,
    COUNT(*) FILTER (WHERE taxa_ruim_anterior_vendedor IS NULL) AS taxa_ruim_nula,
    MIN(taxa_ruim_anterior_vendedor) AS min_taxa_ruim,
    MAX(taxa_ruim_anterior_vendedor) AS max_taxa_ruim
FROM historico_por_pedido;