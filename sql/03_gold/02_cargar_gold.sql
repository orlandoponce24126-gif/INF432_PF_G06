USE Olist_DW;
GO

-- =====================================================================
-- gold.usp_cargar_gold
-- Carga del modelo estrella ORO.
--
--  * Dimensiones por SCD tipo 1 con MERGE: las claves sustitutas se
--    mantienen estables entre ejecuciones (no se borran/reinsertan).
--  * Miembro desconocido (sk = 0 / fecha_key = 0) en cada dimension.
--  * Dos hechos: gold.fact_ventas_items (grano item) y
--    gold.fact_pedidos (grano pedido) -> sin doble conteo.
--  * Se excluyen de los hechos los pedidos 'canceled' y 'unavailable'.
--  * Todo el proceso es atomico (una transaccion + TRY/CATCH).
--  * Hint MAXDOP 1 / MAX_GRANT_PERCENT para servidores con poca memoria.
-- =====================================================================
CREATE OR ALTER PROCEDURE gold.usp_cargar_gold
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @inicio         DATETIME2,
            @filas          BIGINT,
            @suma_control   DECIMAL(18,2),
            @etapa          NVARCHAR(200) = 'inicio',
            @fecha_min      DATE,
            @fecha_max      DATE;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- -------------------------------------------------------------
        -- Miembros desconocidos
        -- -------------------------------------------------------------
        IF NOT EXISTS (SELECT 1 FROM gold.dim_tiempo WHERE fecha_key = 0)
            INSERT INTO gold.dim_tiempo (
                fecha_key, fecha, anio, trimestre, mes, nombre_mes, anio_mes,
                dia_mes, dia_semana_iso, nombre_dia, es_fin_de_semana
            )
            VALUES (0, '1900-01-01', 1900, 1, 1, 'Desconocido', '1900-01', 1, 1, 'Desconocido', 0);

        IF NOT EXISTS (SELECT 1 FROM gold.dim_cliente WHERE cliente_sk = 0)
        BEGIN
            SET IDENTITY_INSERT gold.dim_cliente ON;
            INSERT INTO gold.dim_cliente (cliente_sk, customer_unique_id, codigo_postal, ciudad, estado, latitud, longitud)
            VALUES (0, '__DESCONOCIDO__', NULL, N'Desconocido', NULL, NULL, NULL);
            SET IDENTITY_INSERT gold.dim_cliente OFF;
        END;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_producto WHERE producto_sk = 0)
        BEGIN
            SET IDENTITY_INSERT gold.dim_producto ON;
            INSERT INTO gold.dim_producto (producto_sk, product_id, categoria_pt, categoria_en, cantidad_fotos)
            VALUES (0, '__DESCONOCIDO__', N'Desconocido', N'Unknown', NULL);
            SET IDENTITY_INSERT gold.dim_producto OFF;
        END;

        IF NOT EXISTS (SELECT 1 FROM gold.dim_vendedor WHERE vendedor_sk = 0)
        BEGIN
            SET IDENTITY_INSERT gold.dim_vendedor ON;
            INSERT INTO gold.dim_vendedor (vendedor_sk, seller_id, codigo_postal, ciudad, estado, latitud, longitud)
            VALUES (0, '__DESCONOCIDO__', NULL, N'Desconocido', NULL, NULL, NULL);
            SET IDENTITY_INSERT gold.dim_vendedor OFF;
        END;

        -- -------------------------------------------------------------
        -- 1. Dimension Tiempo (MERGE, grano dia)
        -- -------------------------------------------------------------
        SET @etapa = 'gold.dim_tiempo';
        SET @inicio = SYSDATETIME();

        SELECT @fecha_min = CAST(DATEADD(DAY, -1, MIN(order_purchase_timestamp)) AS DATE)
        FROM silver.olist_orders WHERE order_purchase_timestamp IS NOT NULL;
        SELECT @fecha_max = CAST(DATEADD(DAY, 1, MAX(COALESCE(
                   order_estimated_delivery_date, order_delivered_customer_date, order_purchase_timestamp))) AS DATE)
        FROM silver.olist_orders WHERE order_purchase_timestamp IS NOT NULL;

        ;WITH fechas AS (
            SELECT @fecha_min AS fecha
            UNION ALL
            SELECT DATEADD(DAY, 1, fecha) FROM fechas WHERE fecha < @fecha_max
        ),
        feriados AS (
            SELECT DISTINCT fecha_feriado FROM silver.feriados
        )
        MERGE gold.dim_tiempo AS t
        USING (
            SELECT
                CAST(CONVERT(CHAR(8), f.fecha, 112) AS INT) AS fecha_key,
                f.fecha,
                DATEPART(YEAR, f.fecha)    AS anio,
                DATEPART(QUARTER, f.fecha) AS trimestre,
                DATEPART(MONTH, f.fecha)   AS mes,
                DATENAME(MONTH, f.fecha)   AS nombre_mes,
                CONVERT(CHAR(7), f.fecha, 120) AS anio_mes,
                DATEPART(DAY, f.fecha)     AS dia_mes,
                ((DATEPART(WEEKDAY, f.fecha) + @@DATEFIRST - 2) % 7) + 1 AS dia_semana_iso,
                DATENAME(WEEKDAY, f.fecha) AS nombre_dia,
                CASE WHEN ((DATEPART(WEEKDAY, f.fecha) + @@DATEFIRST - 2) % 7) + 1 IN (6, 7) THEN 1 ELSE 0 END AS es_fin_de_semana,
                CASE WHEN fe.fecha_feriado IS NULL THEN 0 ELSE 1 END AS es_feriado
            FROM fechas f
            LEFT JOIN feriados fe ON fe.fecha_feriado = f.fecha
        ) AS s
        ON t.fecha_key = s.fecha_key
        WHEN MATCHED THEN UPDATE SET
            fecha = s.fecha, anio = s.anio, trimestre = s.trimestre, mes = s.mes,
            nombre_mes = s.nombre_mes, anio_mes = s.anio_mes, dia_mes = s.dia_mes,
            dia_semana_iso = s.dia_semana_iso, nombre_dia = s.nombre_dia, es_fin_de_semana = s.es_fin_de_semana,
            es_feriado = s.es_feriado
        WHEN NOT MATCHED BY TARGET THEN INSERT (
            fecha_key, fecha, anio, trimestre, mes, nombre_mes, anio_mes,
            dia_mes, dia_semana_iso, nombre_dia, es_fin_de_semana, es_feriado
        )
        VALUES (
            s.fecha_key, s.fecha, s.anio, s.trimestre, s.mes, s.nombre_mes, s.anio_mes,
            s.dia_mes, s.dia_semana_iso, s.nombre_dia, s.es_fin_de_semana, s.es_feriado
        )
        OPTION (MAXRECURSION 0, MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SELECT @filas = COUNT(*) FROM gold.dim_tiempo;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('GOLD', 'gold.dim_tiempo', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

        -- -------------------------------------------------------------
        -- 2. Dimension Cliente (MERGE, grano customer_unique_id)
        -- -------------------------------------------------------------
        SET @etapa = 'gold.dim_cliente';
        SET @inicio = SYSDATETIME();

        ;WITH ranked AS (
            SELECT
                c.customer_unique_id,
                c.customer_zip_code_prefix AS codigo_postal,
                c.customer_city            AS ciudad,
                c.customer_state           AS estado,
                g.geolocation_lat          AS latitud,
                g.geolocation_lng          AS longitud,
                ROW_NUMBER() OVER (PARTITION BY c.customer_unique_id ORDER BY c.customer_id) AS rn
            FROM silver.olist_customers c
            LEFT JOIN silver.olist_geolocation g
                ON c.customer_zip_code_prefix = g.geolocation_zip_code_prefix
        )
        MERGE gold.dim_cliente AS t
        USING (
            SELECT customer_unique_id, codigo_postal, ciudad, estado, latitud, longitud
            FROM ranked WHERE rn = 1
        ) AS s
        ON t.customer_unique_id = s.customer_unique_id
        WHEN MATCHED THEN UPDATE SET
            codigo_postal = s.codigo_postal, ciudad = s.ciudad, estado = s.estado,
            latitud = s.latitud, longitud = s.longitud
        WHEN NOT MATCHED BY TARGET THEN INSERT (
            customer_unique_id, codigo_postal, ciudad, estado, latitud, longitud
        )
        VALUES (
            s.customer_unique_id, s.codigo_postal, s.ciudad, s.estado, s.latitud, s.longitud
        )
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SELECT @filas = COUNT(*) FROM gold.dim_cliente;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('GOLD', 'gold.dim_cliente', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

        -- -------------------------------------------------------------
        -- 3. Dimension Producto (MERGE)
        -- -------------------------------------------------------------
        SET @etapa = 'gold.dim_producto';
        SET @inicio = SYSDATETIME();

        MERGE gold.dim_producto AS t
        USING (
            SELECT
                p.product_id,
                p.product_category_name    AS categoria_pt,
                p.product_category_english AS categoria_en,
                p.product_photos_qty       AS cantidad_fotos,
                p.product_weight_g         AS peso_gramos,
                p.product_length_cm        AS longitud_cm,
                p.product_height_cm        AS altura_cm,
                p.product_width_cm         AS ancho_cm,
                CAST(
                    COALESCE(p.product_length_cm, 0) *
                    COALESCE(p.product_height_cm, 0) *
                    COALESCE(p.product_width_cm, 0)
                    AS DECIMAL(18,2)
                ) AS volumen_cm3
            FROM silver.olist_products p
        ) AS s
        ON t.product_id = s.product_id
        WHEN MATCHED THEN UPDATE SET
            categoria_pt = s.categoria_pt, categoria_en = s.categoria_en, cantidad_fotos = s.cantidad_fotos,
            peso_gramos = s.peso_gramos, longitud_cm = s.longitud_cm, altura_cm = s.altura_cm,
            ancho_cm = s.ancho_cm, volumen_cm3 = s.volumen_cm3
        WHEN NOT MATCHED BY TARGET THEN INSERT (
            product_id, categoria_pt, categoria_en, cantidad_fotos,
            peso_gramos, longitud_cm, altura_cm, ancho_cm, volumen_cm3
        )
        VALUES (
            s.product_id, s.categoria_pt, s.categoria_en, s.cantidad_fotos,
            s.peso_gramos, s.longitud_cm, s.altura_cm, s.ancho_cm, s.volumen_cm3
        )
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SELECT @filas = COUNT(*) FROM gold.dim_producto;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('GOLD', 'gold.dim_producto', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

        -- -------------------------------------------------------------
        -- 4. Dimension Vendedor (MERGE)
        -- -------------------------------------------------------------
        SET @etapa = 'gold.dim_vendedor';
        SET @inicio = SYSDATETIME();

        MERGE gold.dim_vendedor AS t
        USING (
            SELECT
                s.seller_id,
                s.seller_zip_code_prefix AS codigo_postal,
                s.seller_city            AS ciudad,
                s.seller_state           AS estado,
                g.geolocation_lat        AS latitud,
                g.geolocation_lng        AS longitud
            FROM silver.olist_sellers s
            LEFT JOIN silver.olist_geolocation g
                ON s.seller_zip_code_prefix = g.geolocation_zip_code_prefix
        ) AS s
        ON t.seller_id = s.seller_id
        WHEN MATCHED THEN UPDATE SET
            codigo_postal = s.codigo_postal, ciudad = s.ciudad, estado = s.estado,
            latitud = s.latitud, longitud = s.longitud
        WHEN NOT MATCHED BY TARGET THEN INSERT (
            seller_id, codigo_postal, ciudad, estado, latitud, longitud
        )
        VALUES (
            s.seller_id, s.codigo_postal, s.ciudad, s.estado, s.latitud, s.longitud
        )
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SELECT @filas = COUNT(*) FROM gold.dim_vendedor;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('GOLD', 'gold.dim_vendedor', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

        -- -------------------------------------------------------------
        -- 5. Hecho de items (grano item). Solo medidas de item.
        -- -------------------------------------------------------------
        SET @etapa = 'gold.fact_ventas_items';
        SET @inicio = SYSDATETIME();
        TRUNCATE TABLE gold.fact_ventas_items;

        INSERT INTO gold.fact_ventas_items (
            order_id, order_item_id, fecha_pedido_key, cliente_sk, producto_sk, vendedor_sk,
            order_status, precio_item, valor_flete, total_item
        )
        SELECT
            oi.order_id,
            oi.order_item_id,
            CASE WHEN o.order_purchase_timestamp IS NULL THEN 0
                 ELSE CAST(CONVERT(CHAR(8), CAST(o.order_purchase_timestamp AS DATE), 112) AS INT) END,
            COALESCE(dc.cliente_sk, 0),
            COALESCE(dp.producto_sk, 0),
            COALESCE(dv.vendedor_sk, 0),
            o.order_status,
            oi.price,
            oi.freight_value,
            oi.price + oi.freight_value
        FROM silver.olist_order_items oi
        INNER JOIN silver.olist_orders o
            ON oi.order_id = o.order_id
        INNER JOIN silver.olist_customers c
            ON o.customer_id = c.customer_id
        LEFT JOIN gold.dim_cliente dc
            ON c.customer_unique_id = dc.customer_unique_id
        LEFT JOIN gold.dim_producto dp
            ON oi.product_id = dp.product_id
        LEFT JOIN gold.dim_vendedor dv
            ON oi.seller_id = dv.seller_id
        WHERE o.order_status NOT IN ('canceled', 'unavailable')
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SET @filas = @@ROWCOUNT;
        SELECT @suma_control = COALESCE(SUM(total_item), 0) FROM gold.fact_ventas_items;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, suma_control, duracion_ms, estado)
        VALUES ('GOLD', 'gold.fact_ventas_items', @filas, @filas, @suma_control,
                DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

        -- -------------------------------------------------------------
        -- 6. Hecho de pedidos (grano pedido). Medidas de pedido.
        -- -------------------------------------------------------------
        SET @etapa = 'gold.fact_pedidos';
        SET @inicio = SYSDATETIME();
        TRUNCATE TABLE gold.fact_pedidos;

        ;WITH items_agg AS (
            SELECT
                order_id,
                COUNT(*)                         AS cantidad_items,
                SUM(price)                       AS valor_productos,
                SUM(freight_value)               AS valor_flete,
                SUM(price + freight_value)       AS valor_total
            FROM silver.olist_order_items
            GROUP BY order_id
        ),
        pagos AS (
            SELECT
                order_id,
                SUM(payment_value)               AS monto_pagado,
                MAX(payment_installments)        AS cuotas_maximas
            FROM silver.olist_order_payments
            GROUP BY order_id
        ),
        resenas AS (
            SELECT
                order_id,
                AVG(CAST(review_score AS DECIMAL(4,2))) AS puntaje_resena_promedio
            FROM silver.olist_order_reviews
            WHERE review_score IS NOT NULL
            GROUP BY order_id
        )
        INSERT INTO gold.fact_pedidos (
            order_id, fecha_pedido_key, cliente_sk, order_status,
            fecha_compra, fecha_entrega_cliente, fecha_entrega_estimada, cantidad_items,
            valor_productos, valor_flete, valor_total, monto_pagado, cuotas_maximas,
            puntaje_resena_promedio, dias_entrega_real, dias_retraso_vs_estimado, entregado_a_tiempo
        )
        SELECT
            o.order_id,
            CASE WHEN o.order_purchase_timestamp IS NULL THEN 0
                 ELSE CAST(CONVERT(CHAR(8), CAST(o.order_purchase_timestamp AS DATE), 112) AS INT) END,
            COALESCE(dc.cliente_sk, 0),
            o.order_status,
            o.order_purchase_timestamp,
            o.order_delivered_customer_date,
            o.order_estimated_delivery_date,
            ia.cantidad_items,
            ia.valor_productos,
            ia.valor_flete,
            ia.valor_total,
            COALESCE(pp.monto_pagado, 0),
            COALESCE(pp.cuotas_maximas, 1),
            rp.puntaje_resena_promedio,
            CASE WHEN o.order_purchase_timestamp IS NOT NULL AND o.order_delivered_customer_date IS NOT NULL
                 THEN DATEDIFF(DAY, o.order_purchase_timestamp, o.order_delivered_customer_date) END,
            CASE WHEN o.order_delivered_customer_date IS NOT NULL AND o.order_estimated_delivery_date IS NOT NULL
                 THEN DATEDIFF(DAY, o.order_estimated_delivery_date, o.order_delivered_customer_date) END,
            CASE WHEN o.order_delivered_customer_date IS NOT NULL AND o.order_estimated_delivery_date IS NOT NULL
                 THEN CASE WHEN CAST(o.order_delivered_customer_date AS DATE) <= CAST(o.order_estimated_delivery_date AS DATE)
                           THEN 1 ELSE 0 END END
        FROM silver.olist_orders o
        INNER JOIN silver.olist_customers c
            ON o.customer_id = c.customer_id
        INNER JOIN items_agg ia
            ON o.order_id = ia.order_id
        LEFT JOIN gold.dim_cliente dc
            ON c.customer_unique_id = dc.customer_unique_id
        LEFT JOIN pagos pp
            ON o.order_id = pp.order_id
        LEFT JOIN resenas rp
            ON o.order_id = rp.order_id
        WHERE o.order_status NOT IN ('canceled', 'unavailable')
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SET @filas = @@ROWCOUNT;
        SELECT @suma_control = COALESCE(SUM(monto_pagado), 0) FROM gold.fact_pedidos;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, suma_control, duracion_ms, estado)
        VALUES ('GOLD', 'gold.fact_pedidos', @filas, @filas, @suma_control,
                DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

        -- Dejar IDENTITY_INSERT apagado por seguridad
        SET IDENTITY_INSERT gold.dim_cliente  OFF;
        SET IDENTITY_INSERT gold.dim_producto OFF;
        SET IDENTITY_INSERT gold.dim_vendedor OFF;

        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_cargadas, estado, mensaje_error)
        VALUES ('GOLD', @etapa, 0, 'ERROR', ERROR_MESSAGE());
    END CATCH;
END;
GO

EXEC gold.usp_cargar_gold;

SELECT log_id, capa, tabla_destino, filas_origen, filas_cargadas, suma_control, duracion_ms, estado,
       LEFT(mensaje_error, 160) AS detalle_error
FROM etl.dwh_load_log
WHERE capa = 'GOLD'
ORDER BY log_id DESC;
GO
