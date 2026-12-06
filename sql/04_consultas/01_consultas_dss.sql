USE Olist_DW;
GO

-- 1. Evolución mensual de ventas, ítems y tasa de entrega a tiempo
SELECT
    t.anio_mes,
    COUNT(DISTINCT f.order_id) AS total_pedidos,
    COUNT(*) AS total_items,
    SUM(f.precio_item) AS venta_productos,
    SUM(f.valor_flete) AS total_flete,
    SUM(f.total_item) AS venta_total,
    CAST(AVG(CAST(f.entregado_a_tiempo AS DECIMAL(5,4))) * 100 AS DECIMAL(5,2)) AS pct_entregado_a_tiempo,
    CAST(AVG(f.puntaje_resena_promedio) AS DECIMAL(4,2)) AS puntaje_promedio
FROM gold.fact_ventas_pedido f
INNER JOIN gold.dim_tiempo t
    ON f.fecha_pedido_key = t.fecha_key
GROUP BY t.anio_mes
ORDER BY t.anio_mes;

-- 2. Top 10 categorías por ingreso total (en inglés y portugués)
SELECT TOP 10
    p.categoria_en,
    p.categoria_pt,
    COUNT(DISTINCT f.order_id) AS pedidos,
    COUNT(*) AS items_vendidos,
    SUM(f.total_item) AS ingreso_total,
    CAST(AVG(f.puntaje_resena_promedio) AS DECIMAL(4,2)) AS puntaje_promedio
FROM gold.fact_ventas_pedido f
INNER JOIN gold.dim_producto p
    ON f.producto_sk = p.producto_sk
GROUP BY p.categoria_en, p.categoria_pt
ORDER BY ingreso_total DESC;

-- 3. Desempeño por estado del cliente (logística vs. reseña)
SELECT
    c.estado AS estado_cliente,
    COUNT(DISTINCT f.order_id) AS total_pedidos,
    SUM(f.total_item) AS venta_total,
    CAST(AVG(CAST(f.dias_entrega_real AS DECIMAL(8,2))) AS DECIMAL(6,2)) AS prom_dias_entrega,
    CAST(AVG(CAST(f.entregado_a_tiempo AS DECIMAL(5,4))) * 100 AS DECIMAL(5,2)) AS pct_a_tiempo,
    CAST(AVG(f.puntaje_resena_promedio) AS DECIMAL(4,2)) AS puntaje_promedio
FROM gold.fact_ventas_pedido f
INNER JOIN gold.dim_cliente c
    ON f.cliente_sk = c.cliente_sk
WHERE c.estado IS NOT NULL
GROUP BY c.estado
ORDER BY venta_total DESC;

-- 4. Auditoría completa de cargas del DWH (Bronce, Plata y Oro)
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