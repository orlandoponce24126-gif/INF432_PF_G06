USE Olist_DW;
GO

-- =====================================================================
-- CONSULTAS DSS + VISTAS PARA MINERIA
--
-- Hechos separados por grano (evita doble conteo):
--   gold.fact_pedidos      -> 1 fila por PEDIDO
--   gold.fact_ventas_items -> 1 fila por ITEM
-- =====================================================================

-- ---------------------------------------------------------------------
-- A. VISTAS PARA MINERIA (tablas planas listas para Power BI / R / Python)
-- ---------------------------------------------------------------------
CREATE OR ALTER VIEW gold.vw_mineria_cliente AS
WITH base AS (
    SELECT
        f.cliente_sk,
        COUNT(DISTINCT f.order_id)                 AS pedidos,
        SUM(f.cantidad_items)                      AS items,
        SUM(f.valor_total)                         AS venta_total,
        AVG(f.valor_total)                         AS ticket_promedio,
        MAX(CAST(f.fecha_compra AS DATE))          AS ultima_compra,
        AVG(CAST(f.dias_entrega_real AS DECIMAL(10,2)))        AS prom_dias_entrega,
        AVG(CAST(f.entregado_a_tiempo AS DECIMAL(10,4)))       AS pct_a_tiempo,
        AVG(f.puntaje_resena_promedio)             AS puntaje_promedio,
        AVG(CAST(f.cuotas_maximas AS DECIMAL(10,2)))           AS cuotas_promedio
    FROM gold.fact_pedidos f
    WHERE f.cliente_sk <> 0
    GROUP BY f.cliente_sk
), ref AS (
    SELECT MAX(CAST(fecha_compra AS DATE)) AS max_fecha FROM gold.fact_pedidos
)
SELECT
    c.cliente_sk,
    c.customer_unique_id,
    c.estado,
    c.ciudad,
    b.pedidos,
    b.items,
    b.venta_total,
    CAST(b.ticket_promedio AS DECIMAL(12,2)) AS ticket_promedio,
    b.ultima_compra,
    DATEDIFF(DAY, b.ultima_compra, r.max_fecha) AS recencia_dias,
    CAST(b.prom_dias_entrega AS DECIMAL(8,2))   AS prom_dias_entrega,
    CAST(b.pct_a_tiempo * 100 AS DECIMAL(5,2))  AS pct_a_tiempo,
    CAST(b.puntaje_promedio AS DECIMAL(4,2))    AS puntaje_promedio,
    CAST(b.cuotas_promedio AS DECIMAL(6,2))     AS cuotas_promedio
FROM base b
CROSS JOIN ref r
INNER JOIN gold.dim_cliente c ON c.cliente_sk = b.cliente_sk;
GO

CREATE OR ALTER VIEW gold.vw_mineria_pedido AS
SELECT
    f.order_id,
    c.estado           AS estado_cliente,
    c.ciudad           AS ciudad_cliente,
    t.anio,
    t.trimestre,
    t.mes,
    t.anio_mes,
    t.dia_semana_iso,
    t.nombre_dia,
    t.es_fin_de_semana,
    f.cantidad_items,
    f.valor_productos,
    f.valor_flete,
    f.valor_total,
    f.monto_pagado,
    f.cuotas_maximas,
    f.puntaje_resena_promedio,
    f.dias_entrega_real,
    f.dias_retraso_vs_estimado,
    f.entregado_a_tiempo
FROM gold.fact_pedidos f
INNER JOIN gold.dim_cliente c ON c.cliente_sk = f.cliente_sk
INNER JOIN gold.dim_tiempo  t ON t.fecha_key   = f.fecha_pedido_key;
GO

CREATE OR ALTER VIEW gold.vw_mineria_item AS
SELECT
    f.order_id,
    f.order_item_id,
    p.categoria_en,
    p.categoria_pt,
    v.estado           AS estado_vendedor,
    v.ciudad           AS ciudad_vendedor,
    c.estado           AS estado_cliente,
    t.anio,
    t.anio_mes,
    t.dia_semana_iso,
    t.es_fin_de_semana,
    f.precio_item,
    f.valor_flete,
    f.total_item
FROM gold.fact_ventas_items f
INNER JOIN gold.dim_producto p ON p.producto_sk = f.producto_sk
INNER JOIN gold.dim_vendedor v ON v.vendedor_sk = f.vendedor_sk
INNER JOIN gold.dim_cliente  c ON c.cliente_sk  = f.cliente_sk
INNER JOIN gold.dim_tiempo   t ON t.fecha_key   = f.fecha_pedido_key;
GO

-- =====================================================================
-- B. CONSULTAS ANALITICAS
-- =====================================================================

-- 1. Evolucion mensual de ventas con acumulado y variacion mes a mes (ventanas)
WITH m AS (
    SELECT
        t.anio_mes,
        COUNT(*)                                     AS total_pedidos,
        SUM(f.cantidad_items)                        AS total_items,
        SUM(f.valor_total)                           AS venta_total,
        AVG(CAST(f.entregado_a_tiempo AS DECIMAL(10,4))) * 100 AS pct_a_tiempo,
        AVG(f.puntaje_resena_promedio)               AS puntaje_promedio
    FROM gold.fact_pedidos f
    INNER JOIN gold.dim_tiempo t ON t.fecha_key = f.fecha_pedido_key
    WHERE t.fecha_key <> 0
    GROUP BY t.anio_mes
)
SELECT
    anio_mes,
    total_pedidos,
    total_items,
    venta_total,
    SUM(venta_total) OVER (ORDER BY anio_mes ROWS UNBOUNDED PRECEDING) AS venta_acumulada,
    venta_total - LAG(venta_total) OVER (ORDER BY anio_mes)            AS variacion_abs,
    CAST(100.0 * (venta_total - LAG(venta_total) OVER (ORDER BY anio_mes))
         / NULLIF(LAG(venta_total) OVER (ORDER BY anio_mes), 0) AS DECIMAL(12,2)) AS variacion_pct,
    CAST(pct_a_tiempo AS DECIMAL(5,2)) AS pct_entregado_a_tiempo,
    CAST(puntaje_promedio AS DECIMAL(4,2)) AS puntaje_promedio
FROM m
ORDER BY anio_mes
OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

-- 2. Top 10 categorias por ingreso, con ranking y participacion del total (ventanas)
WITH cat AS (
    SELECT
        p.categoria_en,
        p.categoria_pt,
        COUNT(DISTINCT f.order_id) AS pedidos,
        COUNT(*)                   AS items_vendidos,
        SUM(f.total_item)          AS ingreso_total
    FROM gold.fact_ventas_items f
    INNER JOIN gold.dim_producto p ON p.producto_sk = f.producto_sk
    WHERE f.producto_sk <> 0
    GROUP BY p.categoria_en, p.categoria_pt
)
SELECT TOP 10
    categoria_en,
    categoria_pt,
    pedidos,
    items_vendidos,
    ingreso_total,
    CAST(100.0 * ingreso_total / SUM(ingreso_total) OVER () AS DECIMAL(6,2)) AS pct_del_total,
    RANK() OVER (ORDER BY ingreso_total DESC) AS ranking
FROM cat
ORDER BY ingreso_total DESC
OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

-- 3. Desempeno por estado del cliente (grano pedido)
SELECT
    c.estado AS estado_cliente,
    COUNT(*)                                                   AS total_pedidos,
    SUM(f.valor_total)                                         AS venta_total,
    CAST(AVG(CAST(f.dias_entrega_real AS DECIMAL(8,2))) AS DECIMAL(6,2)) AS prom_dias_entrega,
    CAST(AVG(CAST(f.entregado_a_tiempo AS DECIMAL(5,4))) * 100 AS DECIMAL(5,2)) AS pct_a_tiempo,
    CAST(AVG(f.puntaje_resena_promedio) AS DECIMAL(4,2))       AS puntaje_promedio
FROM gold.fact_pedidos f
INNER JOIN gold.dim_cliente c ON c.cliente_sk = f.cliente_sk
WHERE f.cliente_sk <> 0
  AND c.estado IS NOT NULL
GROUP BY c.estado
ORDER BY venta_total DESC
OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

-- 4. CUBE: ingreso por categoria x anio con subtotales (top 6 categorias)
WITH ventas AS (
    SELECT p.categoria_en, t.anio, f.total_item
    FROM gold.fact_ventas_items f
    INNER JOIN gold.dim_producto p ON p.producto_sk = f.producto_sk
    INNER JOIN gold.dim_tiempo   t ON t.fecha_key   = f.fecha_pedido_key
    WHERE f.producto_sk <> 0
      AND t.fecha_key <> 0
      AND p.categoria_en IN (
            SELECT TOP 6 x.categoria_en
            FROM (
                SELECT p2.categoria_en, SUM(f2.total_item) AS s
                FROM gold.fact_ventas_items f2
                INNER JOIN gold.dim_producto p2 ON p2.producto_sk = f2.producto_sk
                WHERE f2.producto_sk <> 0
                GROUP BY p2.categoria_en
            ) x
            ORDER BY x.s DESC
      )
)
SELECT
    CASE WHEN GROUPING(categoria_en) = 1 THEN '(Todas las categorias)' ELSE categoria_en END AS categoria,
    CASE WHEN GROUPING(anio) = 1 THEN 'Total' ELSE CAST(anio AS VARCHAR(4)) END AS anio,
    SUM(total_item) AS ingreso,
    COUNT(*)        AS items
FROM ventas
GROUP BY CUBE (categoria_en, anio)
ORDER BY GROUPING(categoria_en), categoria, GROUPING(anio), anio
OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

-- 5. ROLLUP: ventas por anio y trimestre con subtotales
SELECT
    CASE WHEN GROUPING(t.anio) = 1 THEN '(Todos los anios)' ELSE CAST(t.anio AS VARCHAR(4)) END AS anio,
    CASE WHEN GROUPING(t.trimestre) = 1 THEN 'Subtotal' ELSE 'T' + CAST(t.trimestre AS VARCHAR(1)) END AS trimestre,
    SUM(f.valor_total) AS venta_total,
    COUNT(*)           AS pedidos
FROM gold.fact_pedidos f
INNER JOIN gold.dim_tiempo t ON t.fecha_key = f.fecha_pedido_key
WHERE t.fecha_key <> 0
GROUP BY ROLLUP (t.anio, t.trimestre)
ORDER BY GROUPING(t.anio), t.anio, GROUPING(t.trimestre), t.trimestre
OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

-- 6. Ranking de vendedores con RANK, participacion, acumulado y cuartil (ventanas)
WITH v AS (
    SELECT
        vd.seller_id,
        vd.estado,
        SUM(f.total_item)          AS ingreso,
        COUNT(*)                   AS items,
        COUNT(DISTINCT f.order_id) AS pedidos
    FROM gold.fact_ventas_items f
    INNER JOIN gold.dim_vendedor vd ON vd.vendedor_sk = f.vendedor_sk
    WHERE f.vendedor_sk <> 0
    GROUP BY vd.seller_id, vd.estado
), ranked AS (
    SELECT
        seller_id, estado, ingreso, items, pedidos,
        RANK() OVER (ORDER BY ingreso DESC) AS ranking,
        CAST(100.0 * ingreso / SUM(ingreso) OVER () AS DECIMAL(6,3)) AS pct_ingreso,
        SUM(ingreso) OVER (ORDER BY ingreso DESC ROWS UNBOUNDED PRECEDING) AS ingreso_acumulado,
        NTILE(4) OVER (ORDER BY ingreso DESC) AS cuartil
    FROM v
)
SELECT TOP 50 *
FROM ranked
ORDER BY ranking
OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

-- 7. Segmentacion RFM de clientes con NTILE sobre la vista de mineria (ventanas)
WITH rfm AS (
    SELECT
        cliente_sk,
        customer_unique_id,
        estado,
        recencia_dias,
        pedidos,
        venta_total,
        NTILE(4) OVER (ORDER BY recencia_dias DESC) AS r_score,
        NTILE(4) OVER (ORDER BY pedidos ASC)        AS f_score,
        NTILE(4) OVER (ORDER BY venta_total ASC)    AS m_score
    FROM gold.vw_mineria_cliente
), seg AS (
    SELECT *,
        CASE
            WHEN r_score >= 3 AND f_score >= 3 AND m_score >= 3 THEN 'VIP'
            WHEN r_score <= 2 AND f_score >= 3                    THEN 'En riesgo'
            WHEN f_score = 1                                     THEN 'Ocasional'
            ELSE 'Regular'
        END AS segmento
    FROM rfm
)
SELECT
    segmento,
    COUNT(*)                       AS clientes,
    SUM(venta_total)               AS ingreso_total,
    CAST(AVG(venta_total) AS DECIMAL(12,2))       AS ticket_promedio,
    CAST(AVG(CAST(recencia_dias AS DECIMAL(10,1))) AS DECIMAL(8,1)) AS recencia_promedio,
    CAST(AVG(CAST(pedidos AS DECIMAL(10,2))) AS DECIMAL(6,2))       AS pedidos_promedio
FROM seg
GROUP BY segmento
ORDER BY ingreso_total DESC
OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

-- 8. Auditoria completa de cargas del DWH (Bronce, Plata y Oro)
SELECT
    log_id,
    capa,
    tabla_destino,
    filas_origen,
    filas_cargadas,
    filas_rechazadas,
    suma_control,
    duracion_ms,
    estado,
    fecha_ejecucion
FROM etl.dwh_load_log
ORDER BY log_id;
GO
