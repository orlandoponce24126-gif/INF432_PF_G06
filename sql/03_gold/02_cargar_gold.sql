USE Olist_DW;
GO

CREATE OR ALTER PROCEDURE gold.usp_cargar_gold
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @inicio DATETIME2;
    DECLARE @filas BIGINT;
    DECLARE @suma_control DECIMAL(18,2);

    -- Limpiar hechos y dimensiones en orden seguro por claves foráneas
    DELETE FROM gold.fact_ventas_pedido;
    DELETE FROM gold.dim_cliente;
    DELETE FROM gold.dim_producto;
    DELETE FROM gold.dim_vendedor;
    DELETE FROM gold.dim_tiempo;

    -- 1. Dimensión Tiempo (rango cubriendo compras y entregas)
    SET @inicio = SYSDATETIME();
    DECLARE @fecha_min DATE = (
        SELECT CAST(DATEADD(DAY, -1, MIN(COALESCE(order_purchase_timestamp, SYSDATETIME()))) AS DATE)
        FROM silver.olist_orders
    );
    DECLARE @fecha_max DATE = (
        SELECT CAST(DATEADD(DAY, 1, MAX(COALESCE(
            order_estimated_delivery_date,
            order_delivered_customer_date,
            order_purchase_timestamp,
            SYSDATETIME()
        ))) AS DATE)
        FROM silver.olist_orders
    );

    ;WITH fechas AS (
        SELECT @fecha_min AS fecha
        UNION ALL
        SELECT DATEADD(DAY, 1, fecha)
        FROM fechas
        WHERE fecha < @fecha_max
    )
    INSERT INTO gold.dim_tiempo (
        fecha_key, fecha, anio, trimestre, mes, nombre_mes,
        anio_mes, dia_mes, dia_semana_iso, nombre_dia, es_fin_de_semana
    )
    SELECT
        CAST(CONVERT(CHAR(8), fecha, 112) AS INT) AS fecha_key,
        fecha,
        DATEPART(YEAR, fecha) AS anio,
        DATEPART(QUARTER, fecha) AS trimestre,
        DATEPART(MONTH, fecha) AS mes,
        DATENAME(MONTH, fecha) AS nombre_mes,
        CONVERT(CHAR(7), fecha, 120) AS anio_mes,
        DATEPART(DAY, fecha) AS dia_mes,
        ((DATEPART(WEEKDAY, fecha) + @@DATEFIRST - 2) % 7) + 1 AS dia_semana_iso,
        DATENAME(WEEKDAY, fecha) AS nombre_dia,
        CASE WHEN ((DATEPART(WEEKDAY, fecha) + @@DATEFIRST - 2) % 7) + 1 IN (6, 7) THEN 1 ELSE 0 END AS es_fin_de_semana
    FROM fechas
    OPTION (MAXRECURSION 0);

    SET @filas = @@ROWCOUNT;
    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
    VALUES ('GOLD', 'gold.dim_tiempo', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

    -- 2. Dimensión Cliente
    SET @inicio = SYSDATETIME();
    INSERT INTO gold.dim_cliente (
        customer_id, customer_unique_id, codigo_postal, ciudad, estado, latitud, longitud
    )
    SELECT
        c.customer_id,
        c.customer_unique_id,
        c.customer_zip_code_prefix,
        c.customer_city,
        c.customer_state,
        g.geolocation_lat,
        g.geolocation_lng
    FROM silver.olist_customers c
    LEFT JOIN silver.olist_geolocation g
        ON c.customer_zip_code_prefix = g.geolocation_zip_code_prefix;

    SET @filas = @@ROWCOUNT;
    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
    VALUES ('GOLD', 'gold.dim_cliente', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

    -- 3. Dimensión Producto
    SET @inicio = SYSDATETIME();
    INSERT INTO gold.dim_producto (
        product_id, categoria_pt, categoria_en, cantidad_fotos,
        peso_gramos, longitud_cm, altura_cm, ancho_cm, volumen_cm3
    )
    SELECT
        p.product_id,
        p.product_category_name,
        p.product_category_english,
        p.product_photos_qty,
        p.product_weight_g,
        p.product_length_cm,
        p.product_height_cm,
        p.product_width_cm,
        CAST(
            COALESCE(p.product_length_cm, 0) *
            COALESCE(p.product_height_cm, 0) *
            COALESCE(p.product_width_cm, 0)
            AS DECIMAL(18,2)
        ) AS volumen_cm3
    FROM silver.olist_products p;

    SET @filas = @@ROWCOUNT;
    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
    VALUES ('GOLD', 'gold.dim_producto', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

    -- 4. Dimensión Vendedor
    SET @inicio = SYSDATETIME();
    INSERT INTO gold.dim_vendedor (
        seller_id, codigo_postal, ciudad, estado, latitud, longitud
    )
    SELECT
        s.seller_id,
        s.seller_zip_code_prefix,
        s.seller_city,
        s.seller_state,
        g.geolocation_lat,
        g.geolocation_lng
    FROM silver.olist_sellers s
    LEFT JOIN silver.olist_geolocation g
        ON s.seller_zip_code_prefix = g.geolocation_zip_code_prefix;

    SET @filas = @@ROWCOUNT;
    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
    VALUES ('GOLD', 'gold.dim_vendedor', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

    -- 5. Tabla de Hechos: Ventas por Ítem de Pedido
    SET @inicio = SYSDATETIME();
    ;WITH pagos_pedido AS (
        SELECT
            order_id,
            SUM(payment_value) AS monto_pagado_pedido,
            MAX(payment_installments) AS cuotas_maximas_pedido
        FROM silver.olist_order_payments
        GROUP BY order_id
    ),
    resenas_pedido AS (
        SELECT
            order_id,
            AVG(CAST(review_score AS DECIMAL(4,2))) AS puntaje_resena_promedio
        FROM silver.olist_order_reviews
        WHERE review_score IS NOT NULL
        GROUP BY order_id
    )
    INSERT INTO gold.fact_ventas_pedido (
        order_id, order_item_id, fecha_pedido_key,
        cliente_sk, producto_sk, vendedor_sk,
        order_status, fecha_compra, fecha_entrega_cliente, fecha_entrega_estimada,
        precio_item, valor_flete, total_item,
        monto_pagado_pedido, cuotas_maximas_pedido, puntaje_resena_promedio,
        dias_entrega_real, dias_retraso_vs_estimado, entregado_a_tiempo
    )
    SELECT
        oi.order_id,
        oi.order_item_id,
        CASE
            WHEN o.order_purchase_timestamp IS NOT NULL
            THEN CAST(CONVERT(CHAR(8), CAST(o.order_purchase_timestamp AS DATE), 112) AS INT)
        END AS fecha_pedido_key,
        dc.cliente_sk,
        dp.producto_sk,
        dv.vendedor_sk,
        o.order_status,
        o.order_purchase_timestamp,
        o.order_delivered_customer_date,
        o.order_estimated_delivery_date,
        oi.price AS precio_item,
        oi.freight_value AS valor_flete,
        (oi.price + oi.freight_value) AS total_item,
        COALESCE(pp.monto_pagado_pedido, 0) AS monto_pagado_pedido,
        COALESCE(pp.cuotas_maximas_pedido, 1) AS cuotas_maximas_pedido,
        rp.puntaje_resena_promedio,
        CASE
            WHEN o.order_purchase_timestamp IS NOT NULL AND o.order_delivered_customer_date IS NOT NULL
            THEN DATEDIFF(DAY, o.order_purchase_timestamp, o.order_delivered_customer_date)
        END AS dias_entrega_real,
        CASE
            WHEN o.order_delivered_customer_date IS NOT NULL AND o.order_estimated_delivery_date IS NOT NULL
            THEN DATEDIFF(DAY, o.order_estimated_delivery_date, o.order_delivered_customer_date)
        END AS dias_retraso_vs_estimado,
        CASE
            WHEN o.order_delivered_customer_date IS NOT NULL AND o.order_estimated_delivery_date IS NOT NULL
            THEN CASE WHEN CAST(o.order_delivered_customer_date AS DATE) <= CAST(o.order_estimated_delivery_date AS DATE) THEN 1 ELSE 0 END
        END AS entregado_a_tiempo
    FROM silver.olist_order_items oi
    INNER JOIN silver.olist_orders o
        ON oi.order_id = o.order_id
    LEFT JOIN gold.dim_cliente dc
        ON o.customer_id = dc.customer_id
    LEFT JOIN gold.dim_producto dp
        ON oi.product_id = dp.product_id
    LEFT JOIN gold.dim_vendedor dv
        ON oi.seller_id = dv.seller_id
    LEFT JOIN pagos_pedido pp
        ON oi.order_id = pp.order_id
    LEFT JOIN resenas_pedido rp
        ON oi.order_id = rp.order_id;

    SET @filas = @@ROWCOUNT;
    SELECT @suma_control = COALESCE(SUM(total_item), 0) FROM gold.fact_ventas_pedido;

    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, suma_control, duracion_ms, estado)
    VALUES ('GOLD', 'gold.fact_ventas_pedido', @filas, @filas, @suma_control, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
END;
GO

EXEC gold.usp_cargar_gold;

SELECT log_id, capa, tabla_destino, filas_cargadas, suma_control, duracion_ms, estado
FROM etl.dwh_load_log
WHERE capa = 'GOLD'
ORDER BY log_id;
GO