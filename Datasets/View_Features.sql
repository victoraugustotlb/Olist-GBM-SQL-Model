DROP VIEW IF EXISTS vw_olist_treino;

CREATE OR REPLACE VIEW vw_olist_treino AS
WITH itens_por_pedido AS (
    SELECT
        oi.order_id,
        COUNT(*) AS qtd_itens,
        COUNT(DISTINCT oi.seller_id) AS qtd_vendedores_distintos,
        COUNT(DISTINCT oi.product_id) AS qtd_produtos_distintos,
        MIN(oi.seller_id) AS seller_id_ref,
        COALESCE(
            MODE() WITHIN GROUP (ORDER BY p.product_category_name),
            'desconhecida'
        ) AS categoria_principal,
        SUM(oi.price) AS valor_produtos,
        SUM(oi.freight_value) AS valor_frete,
        AVG(EXTRACT(EPOCH FROM oi.shipping_limit_date) / 86400.0) AS dias_limite_envio_medio,
        SUM(p.product_weight_g) AS peso_total_g,
        ROUND(AVG(p.product_weight_g)::numeric, 2) AS peso_medio_item_g,
        SUM(
            COALESCE(p.product_length_cm, 0)
            * COALESCE(p.product_height_cm, 0)
            * COALESCE(p.product_width_cm, 0)
        ) AS volume_total_cm3,
        ROUND(
            AVG(
                COALESCE(p.product_length_cm, 0)
                * COALESCE(p.product_height_cm, 0)
                * COALESCE(p.product_width_cm, 0)
            )::numeric,
            2
        ) AS volume_medio_item_cm3
    FROM olist_order_items oi
    LEFT JOIN olist_products p
        ON oi.product_id = p.product_id
    GROUP BY oi.order_id
),
avaliacao_por_pedido AS (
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
),
base_pedidos AS (
    SELECT
        o.order_id,
        o.order_purchase_timestamp,
        EXTRACT(DOW FROM o.order_purchase_timestamp) AS dia_semana_compra,
        EXTRACT(HOUR FROM o.order_purchase_timestamp) AS hora_compra,
        c.customer_state AS uf_cliente,
        s.seller_state AS uf_vendedor,
        i.categoria_principal,
        CASE
            WHEN c.customer_state IS NOT NULL
             AND s.seller_state IS NOT NULL
             AND c.customer_state = s.seller_state THEN 1
            ELSE 0
        END AS mesmo_estado,
        i.qtd_itens,
        i.qtd_vendedores_distintos,
        i.qtd_produtos_distintos,
        i.valor_produtos,
        i.valor_frete,
        ROUND(i.valor_frete / NULLIF(i.qtd_itens, 0), 2) AS frete_medio_por_item,
        ROUND(i.valor_produtos / NULLIF(i.qtd_itens, 0), 2) AS preco_medio_por_item,
        ROUND(i.valor_frete / NULLIF(i.valor_produtos, 0), 4) AS razao_frete_preco,
        i.peso_total_g,
        i.peso_medio_item_g,
        i.volume_total_cm3,
        i.volume_medio_item_cm3,
        h.qtd_pedidos_anteriores_vendedor,
        h.taxa_ruim_anterior_vendedor,
        h.taxa_atraso_anterior_vendedor,
        ROUND((i.dias_limite_envio_medio - EXTRACT(EPOCH FROM o.order_approved_at) / 86400.0)::numeric, 2) AS dias_limite_envio_medio,
        ROUND(EXTRACT(EPOCH FROM (o.order_approved_at - o.order_purchase_timestamp)) / 3600.0, 2) AS horas_ate_aprovacao,
        ROUND(EXTRACT(EPOCH FROM (o.order_delivered_carrier_date - o.order_approved_at)) / 86400.0, 2) AS dias_ate_transportadora,
        ROUND(EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_delivered_carrier_date)) / 86400.0, 2) AS dias_transportadora_ate_cliente,
        ROUND(EXTRACT(EPOCH FROM (o.order_estimated_delivery_date - o.order_purchase_timestamp)) / 86400.0, 2) AS dias_prazo_estimado,
        ROUND(EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_purchase_timestamp)) / 86400.0, 2) AS dias_ate_entrega,
        ROUND(EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_estimated_delivery_date)) / 86400.0, 2) AS dias_diferenca_estimativa,
        CASE
            WHEN o.order_delivered_customer_date > o.order_estimated_delivery_date THEN 1
            ELSE 0
        END AS atrasou_entrega,
        CASE
            WHEN a.review_score <= 2 THEN 1
            ELSE 0
        END AS is_bad_review
    FROM olist_orders o
    INNER JOIN itens_por_pedido i
        ON o.order_id = i.order_id
    INNER JOIN avaliacao_por_pedido a
        ON o.order_id = a.order_id
    LEFT JOIN olist_customers c
        ON o.customer_id = c.customer_id
    LEFT JOIN olist_sellers s
        ON i.seller_id_ref = s.seller_id
    LEFT JOIN historico_por_pedido h
        ON o.order_id = h.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND a.review_score IS NOT NULL
)
SELECT
    *,
    COUNT(*) OVER (
        PARTITION BY categoria_principal
        ORDER BY order_purchase_timestamp, order_id
        ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
    ) AS qtd_pedidos_anteriores_categoria,
    ROUND(
        AVG(is_bad_review::numeric) OVER (
            PARTITION BY categoria_principal
            ORDER BY order_purchase_timestamp, order_id
            ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING
        ),
        4
    ) AS taxa_ruim_anterior_categoria
FROM base_pedidos;