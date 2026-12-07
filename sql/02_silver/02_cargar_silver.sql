USE Olist_DW;
GO

-- =====================================================================
-- silver.usp_cargar_silver
-- Limpieza / estandarizacion de la capa Bronce hacia Plata.
--
-- Mejoras respecto a la version anterior:
--  * TRY/CATCH + transaccion por tabla: si una tabla falla se revierte
--    solo esa tabla (no queda vacia) y se registra estado 'ERROR'.
--  * filas_rechazadas = filas realmente invalidas (registradas en
--    etl.dwh_rejected_rows), no la diferencia origen-cargadas.
--    (La geolocalizacion se agrega por ZIP; eso no es un rechazo.)
--  * Los numericos invalidos (precio/flete/valor/pago) se RECHAZAN;
--    ya no se convierten silenciosamente en 0 con COALESCE.
--  * Duplicados por clave natural: se conserva la version mas reciente
--    ingerida (latest-wins), regla reproducible de reprocesamiento.
--  * Hint MAXDOP 1 / MAX_GRANT_PERCENT para evitar bloqueos por falta
--    de memoria (RESOURCE_SEMAPHORE) en servidores con poca RAM.
-- =====================================================================
CREATE OR ALTER PROCEDURE silver.usp_cargar_silver
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @inicio           DATETIME2,
            @filas_origen     BIGINT,
            @filas_cargadas   BIGINT,
            @filas_rechazadas BIGINT,
            @suma_control     DECIMAL(18,2);

    -- Limpiar rechazos previos de SILVER antes de reprocesar
    DELETE FROM etl.dwh_rejected_rows WHERE capa = 'SILVER';

    -- -----------------------------------------------------------------
    -- 1. Clientes
    -- -----------------------------------------------------------------
    BEGIN TRY
        BEGIN TRANSACTION;
        SET @inicio = SYSDATETIME();
        SELECT @filas_origen = COUNT(*) FROM bronze.olist_customers;

        INSERT INTO etl.dwh_rejected_rows (capa, tabla_origen, motivo_rechazo, datos_resumen)
        SELECT 'SILVER', 'bronze.olist_customers',
               'customer_id o customer_unique_id vacio',
               CONCAT('customer_id=', customer_id)
        FROM bronze.olist_customers
        WHERE NULLIF(LTRIM(RTRIM(customer_id)), '') IS NULL
           OR NULLIF(LTRIM(RTRIM(customer_unique_id)), '') IS NULL;
        SET @filas_rechazadas = @@ROWCOUNT;

        TRUNCATE TABLE silver.olist_customers;
        WITH cte_clientes AS (
            SELECT
                LTRIM(RTRIM(customer_id)) AS customer_id,
                LTRIM(RTRIM(customer_unique_id)) AS customer_unique_id,
                NULLIF(LTRIM(RTRIM(customer_zip_code_prefix)), '') AS customer_zip_code_prefix,
                NULLIF(LOWER(LTRIM(RTRIM(customer_city))), '') AS customer_city,
                NULLIF(UPPER(LTRIM(RTRIM(customer_state))), '') AS customer_state,
                ROW_NUMBER() OVER (PARTITION BY LTRIM(RTRIM(customer_id))
                                   ORDER BY fecha_ingesta DESC) AS rn
            FROM bronze.olist_customers
            WHERE NULLIF(LTRIM(RTRIM(customer_id)), '') IS NOT NULL
              AND NULLIF(LTRIM(RTRIM(customer_unique_id)), '') IS NOT NULL
        )
        INSERT INTO silver.olist_customers (
            customer_id, customer_unique_id, customer_zip_code_prefix, customer_city, customer_state
        )
        SELECT customer_id, customer_unique_id, customer_zip_code_prefix, customer_city, customer_state
        FROM cte_clientes
        WHERE rn = 1
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SET @filas_cargadas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
        VALUES ('SILVER', 'silver.olist_customers', @filas_origen, @filas_cargadas, @filas_rechazadas,
                DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado, mensaje_error)
        VALUES ('SILVER', 'silver.olist_customers', NULL, 0, 0,
                CASE WHEN @inicio IS NULL THEN NULL ELSE DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()) END, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- -----------------------------------------------------------------
    -- 2. Geolocalizacion (agregada por ZIP; la agregacion NO es rechazo)
    -- -----------------------------------------------------------------
    BEGIN TRY
        BEGIN TRANSACTION;
        SET @inicio = SYSDATETIME();
        SELECT @filas_origen = COUNT(*) FROM bronze.olist_geolocation;

        INSERT INTO etl.dwh_rejected_rows (capa, tabla_origen, motivo_rechazo, datos_resumen)
        SELECT 'SILVER', 'bronze.olist_geolocation',
               'ZIP vacio o latitud/longitud no numerica',
               CONCAT('zip=', geolocation_zip_code_prefix, ', lat=', geolocation_lat, ', lng=', geolocation_lng)
        FROM bronze.olist_geolocation
        WHERE NULLIF(LTRIM(RTRIM(geolocation_zip_code_prefix)), '') IS NULL
           OR TRY_CAST(NULLIF(LTRIM(RTRIM(geolocation_lat)), '') AS DECIMAL(12,8)) IS NULL
           OR TRY_CAST(NULLIF(LTRIM(RTRIM(geolocation_lng)), '') AS DECIMAL(12,8)) IS NULL;
        SET @filas_rechazadas = @@ROWCOUNT;

        TRUNCATE TABLE silver.olist_geolocation;
        WITH cte_geo_limpia AS (
            SELECT
                LTRIM(RTRIM(geolocation_zip_code_prefix)) AS zip_prefix,
                TRY_CAST(NULLIF(LTRIM(RTRIM(geolocation_lat)), '') AS DECIMAL(12,8)) AS lat,
                TRY_CAST(NULLIF(LTRIM(RTRIM(geolocation_lng)), '') AS DECIMAL(12,8)) AS lng,
                NULLIF(LOWER(LTRIM(RTRIM(geolocation_city))), '') AS city,
                NULLIF(UPPER(LTRIM(RTRIM(geolocation_state))), '') AS state_code
            FROM bronze.olist_geolocation
            WHERE NULLIF(LTRIM(RTRIM(geolocation_zip_code_prefix)), '') IS NOT NULL
              AND TRY_CAST(NULLIF(LTRIM(RTRIM(geolocation_lat)), '') AS DECIMAL(12,8)) IS NOT NULL
              AND TRY_CAST(NULLIF(LTRIM(RTRIM(geolocation_lng)), '') AS DECIMAL(12,8)) IS NOT NULL
        ),
        cte_geo_agg AS (
            SELECT
                zip_prefix,
                AVG(lat) AS geolocation_lat,
                AVG(lng) AS geolocation_lng,
                MAX(city) AS geolocation_city,
                MAX(state_code) AS geolocation_state
            FROM cte_geo_limpia
            GROUP BY zip_prefix
        )
        INSERT INTO silver.olist_geolocation (
            geolocation_zip_code_prefix, geolocation_lat, geolocation_lng, geolocation_city, geolocation_state
        )
        SELECT zip_prefix, geolocation_lat, geolocation_lng, geolocation_city, geolocation_state
        FROM cte_geo_agg
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SET @filas_cargadas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
        VALUES ('SILVER', 'silver.olist_geolocation', @filas_origen, @filas_cargadas, @filas_rechazadas,
                DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado, mensaje_error)
        VALUES ('SILVER', 'silver.olist_geolocation', NULL, 0, 0,
                CASE WHEN @inicio IS NULL THEN NULL ELSE DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()) END, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- -----------------------------------------------------------------
    -- 3. Pedidos
    -- -----------------------------------------------------------------
    BEGIN TRY
        BEGIN TRANSACTION;
        SET @inicio = SYSDATETIME();
        SELECT @filas_origen = COUNT(*) FROM bronze.olist_orders;

        INSERT INTO etl.dwh_rejected_rows (capa, tabla_origen, motivo_rechazo, datos_resumen)
        SELECT 'SILVER', 'bronze.olist_orders',
               'order_id o customer_id vacio',
               CONCAT('order_id=', order_id)
        FROM bronze.olist_orders
        WHERE NULLIF(LTRIM(RTRIM(order_id)), '') IS NULL
           OR NULLIF(LTRIM(RTRIM(customer_id)), '') IS NULL;
        SET @filas_rechazadas = @@ROWCOUNT;

        TRUNCATE TABLE silver.olist_orders;
        WITH cte_pedidos AS (
            SELECT
                LTRIM(RTRIM(order_id)) AS order_id,
                LTRIM(RTRIM(customer_id)) AS customer_id,
                COALESCE(NULLIF(LOWER(LTRIM(RTRIM(order_status))), ''), 'unknown') AS order_status,
                TRY_CAST(NULLIF(LTRIM(RTRIM(order_purchase_timestamp)), '') AS DATETIME2) AS order_purchase_timestamp,
                TRY_CAST(NULLIF(LTRIM(RTRIM(order_approved_at)), '') AS DATETIME2) AS order_approved_at,
                TRY_CAST(NULLIF(LTRIM(RTRIM(order_delivered_carrier_date)), '') AS DATETIME2) AS order_delivered_carrier_date,
                TRY_CAST(NULLIF(LTRIM(RTRIM(order_delivered_customer_date)), '') AS DATETIME2) AS order_delivered_customer_date,
                TRY_CAST(NULLIF(LTRIM(RTRIM(order_estimated_delivery_date)), '') AS DATETIME2) AS order_estimated_delivery_date,
                ROW_NUMBER() OVER (PARTITION BY LTRIM(RTRIM(order_id))
                                   ORDER BY fecha_ingesta DESC) AS rn
            FROM bronze.olist_orders
            WHERE NULLIF(LTRIM(RTRIM(order_id)), '') IS NOT NULL
              AND NULLIF(LTRIM(RTRIM(customer_id)), '') IS NOT NULL
        )
        INSERT INTO silver.olist_orders (
            order_id, customer_id, order_status,
            order_purchase_timestamp, order_approved_at,
            order_delivered_carrier_date, order_delivered_customer_date, order_estimated_delivery_date
        )
        SELECT order_id, customer_id, order_status,
               order_purchase_timestamp, order_approved_at,
               order_delivered_carrier_date, order_delivered_customer_date, order_estimated_delivery_date
        FROM cte_pedidos
        WHERE rn = 1
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SET @filas_cargadas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
        VALUES ('SILVER', 'silver.olist_orders', @filas_origen, @filas_cargadas, @filas_rechazadas,
                DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado, mensaje_error)
        VALUES ('SILVER', 'silver.olist_orders', NULL, 0, 0,
                CASE WHEN @inicio IS NULL THEN NULL ELSE DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()) END, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- -----------------------------------------------------------------
    -- 4. Items de pedido (rechaza precio/flete invalido o negativo)
    -- -----------------------------------------------------------------
    BEGIN TRY
        BEGIN TRANSACTION;
        SET @inicio = SYSDATETIME();
        SELECT @filas_origen = COUNT(*) FROM bronze.olist_order_items;

        INSERT INTO etl.dwh_rejected_rows (capa, tabla_origen, motivo_rechazo, datos_resumen)
        SELECT 'SILVER', 'bronze.olist_order_items',
               'Item invalido: ids vacios o precio/flete no numerico o negativo',
               CONCAT('order_id=', order_id, ', item=', order_item_id, ', price=', price, ', freight=', freight_value)
        FROM bronze.olist_order_items
        WHERE NULLIF(LTRIM(RTRIM(order_id)), '') IS NULL
           OR TRY_CAST(LTRIM(RTRIM(order_item_id)) AS INT) IS NULL
           OR NULLIF(LTRIM(RTRIM(product_id)), '') IS NULL
           OR NULLIF(LTRIM(RTRIM(seller_id)), '') IS NULL
           OR TRY_CAST(NULLIF(LTRIM(RTRIM(price)), '') AS DECIMAL(12,2)) IS NULL
           OR TRY_CAST(NULLIF(LTRIM(RTRIM(price)), '') AS DECIMAL(12,2)) < 0
           OR TRY_CAST(NULLIF(LTRIM(RTRIM(freight_value)), '') AS DECIMAL(12,2)) IS NULL
           OR TRY_CAST(NULLIF(LTRIM(RTRIM(freight_value)), '') AS DECIMAL(12,2)) < 0;
        SET @filas_rechazadas = @@ROWCOUNT;

        TRUNCATE TABLE silver.olist_order_items;
        WITH cte_items AS (
            SELECT
                LTRIM(RTRIM(order_id)) AS order_id,
                TRY_CAST(LTRIM(RTRIM(order_item_id)) AS INT) AS order_item_id,
                LTRIM(RTRIM(product_id)) AS product_id,
                LTRIM(RTRIM(seller_id)) AS seller_id,
                TRY_CAST(NULLIF(LTRIM(RTRIM(shipping_limit_date)), '') AS DATETIME2) AS shipping_limit_date,
                TRY_CAST(NULLIF(LTRIM(RTRIM(price)), '') AS DECIMAL(12,2)) AS price,
                TRY_CAST(NULLIF(LTRIM(RTRIM(freight_value)), '') AS DECIMAL(12,2)) AS freight_value,
                ROW_NUMBER() OVER (
                    PARTITION BY LTRIM(RTRIM(order_id)), TRY_CAST(LTRIM(RTRIM(order_item_id)) AS INT)
                    ORDER BY fecha_ingesta DESC
                ) AS rn
            FROM bronze.olist_order_items
            WHERE NULLIF(LTRIM(RTRIM(order_id)), '') IS NOT NULL
              AND TRY_CAST(LTRIM(RTRIM(order_item_id)) AS INT) IS NOT NULL
              AND NULLIF(LTRIM(RTRIM(product_id)), '') IS NOT NULL
              AND NULLIF(LTRIM(RTRIM(seller_id)), '') IS NOT NULL
              AND TRY_CAST(NULLIF(LTRIM(RTRIM(price)), '') AS DECIMAL(12,2)) >= 0
              AND TRY_CAST(NULLIF(LTRIM(RTRIM(freight_value)), '') AS DECIMAL(12,2)) >= 0
        )
        INSERT INTO silver.olist_order_items (
            order_id, order_item_id, product_id, seller_id, shipping_limit_date, price, freight_value
        )
        SELECT order_id, order_item_id, product_id, seller_id, shipping_limit_date, price, freight_value
        FROM cte_items
        WHERE rn = 1
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SET @filas_cargadas = @@ROWCOUNT;
        SELECT @suma_control = COALESCE(SUM(price + freight_value), 0) FROM silver.olist_order_items;

        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, suma_control, duracion_ms, estado)
        VALUES ('SILVER', 'silver.olist_order_items', @filas_origen, @filas_cargadas, @filas_rechazadas, @suma_control,
                DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado, mensaje_error)
        VALUES ('SILVER', 'silver.olist_order_items', NULL, 0, 0,
                CASE WHEN @inicio IS NULL THEN NULL ELSE DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()) END, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- -----------------------------------------------------------------
    -- 5. Pagos (rechaza valor/cuotas invalidos)
    -- -----------------------------------------------------------------
    BEGIN TRY
        BEGIN TRANSACTION;
        SET @inicio = SYSDATETIME();
        SELECT @filas_origen = COUNT(*) FROM bronze.olist_order_payments;

        INSERT INTO etl.dwh_rejected_rows (capa, tabla_origen, motivo_rechazo, datos_resumen)
        SELECT 'SILVER', 'bronze.olist_order_payments',
               'Pago invalido: ids vacios, valor o cuotas no numericos/negativos',
               CONCAT('order_id=', order_id, ', seq=', payment_sequential, ', value=', payment_value, ', cuotas=', payment_installments)
        FROM bronze.olist_order_payments
        WHERE NULLIF(LTRIM(RTRIM(order_id)), '') IS NULL
           OR TRY_CAST(LTRIM(RTRIM(payment_sequential)) AS INT) IS NULL
           OR TRY_CAST(NULLIF(LTRIM(RTRIM(payment_installments)), '') AS INT) IS NULL
           OR TRY_CAST(NULLIF(LTRIM(RTRIM(payment_value)), '') AS DECIMAL(12,2)) IS NULL
           OR TRY_CAST(NULLIF(LTRIM(RTRIM(payment_value)), '') AS DECIMAL(12,2)) < 0;
        SET @filas_rechazadas = @@ROWCOUNT;

        TRUNCATE TABLE silver.olist_order_payments;
        WITH cte_pagos AS (
            SELECT
                LTRIM(RTRIM(order_id)) AS order_id,
                TRY_CAST(LTRIM(RTRIM(payment_sequential)) AS INT) AS payment_sequential,
                COALESCE(NULLIF(LOWER(LTRIM(RTRIM(payment_type))), ''), 'not_defined') AS payment_type,
                TRY_CAST(LTRIM(RTRIM(payment_installments)) AS INT) AS payment_installments,
                TRY_CAST(NULLIF(LTRIM(RTRIM(payment_value)), '') AS DECIMAL(12,2)) AS payment_value,
                ROW_NUMBER() OVER (
                    PARTITION BY LTRIM(RTRIM(order_id)), TRY_CAST(LTRIM(RTRIM(payment_sequential)) AS INT)
                    ORDER BY fecha_ingesta DESC
                ) AS rn
            FROM bronze.olist_order_payments
            WHERE NULLIF(LTRIM(RTRIM(order_id)), '') IS NOT NULL
              AND TRY_CAST(LTRIM(RTRIM(payment_sequential)) AS INT) IS NOT NULL
              AND TRY_CAST(NULLIF(LTRIM(RTRIM(payment_installments)), '') AS INT) IS NOT NULL
              AND TRY_CAST(NULLIF(LTRIM(RTRIM(payment_value)), '') AS DECIMAL(12,2)) >= 0
        )
        INSERT INTO silver.olist_order_payments (
            order_id, payment_sequential, payment_type, payment_installments, payment_value
        )
        SELECT order_id, payment_sequential, payment_type, payment_installments, payment_value
        FROM cte_pagos
        WHERE rn = 1
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SET @filas_cargadas = @@ROWCOUNT;
        SELECT @suma_control = COALESCE(SUM(payment_value), 0) FROM silver.olist_order_payments;

        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, suma_control, duracion_ms, estado)
        VALUES ('SILVER', 'silver.olist_order_payments', @filas_origen, @filas_cargadas, @filas_rechazadas, @suma_control,
                DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado, mensaje_error)
        VALUES ('SILVER', 'silver.olist_order_payments', NULL, 0, 0,
                CASE WHEN @inicio IS NULL THEN NULL ELSE DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()) END, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- -----------------------------------------------------------------
    -- 6. Resenas (dedup por review_id+order_id, conserva la respuesta
    --    mas reciente)
    -- -----------------------------------------------------------------
    BEGIN TRY
        BEGIN TRANSACTION;
        SET @inicio = SYSDATETIME();
        SELECT @filas_origen = COUNT(*) FROM bronze.olist_order_reviews;

        INSERT INTO etl.dwh_rejected_rows (capa, tabla_origen, motivo_rechazo, datos_resumen)
        SELECT 'SILVER', 'bronze.olist_order_reviews',
               'review_id u order_id vacio',
               CONCAT('review_id=', review_id, ', order_id=', order_id)
        FROM bronze.olist_order_reviews
        WHERE NULLIF(LTRIM(RTRIM(review_id)), '') IS NULL
           OR NULLIF(LTRIM(RTRIM(order_id)), '') IS NULL;
        SET @filas_rechazadas = @@ROWCOUNT;

        TRUNCATE TABLE silver.olist_order_reviews;
        WITH cte_reviews AS (
            SELECT
                LTRIM(RTRIM(review_id)) AS review_id,
                LTRIM(RTRIM(order_id)) AS order_id,
                TRY_CAST(NULLIF(LTRIM(RTRIM(review_score)), '') AS TINYINT) AS review_score,
                NULLIF(LTRIM(RTRIM(review_comment_title)), '') AS review_comment_title,
                NULLIF(LTRIM(RTRIM(review_comment_message)), '') AS review_comment_message,
                TRY_CAST(NULLIF(LTRIM(RTRIM(review_creation_date)), '') AS DATETIME2) AS review_creation_date,
                TRY_CAST(NULLIF(LTRIM(RTRIM(review_answer_timestamp)), '') AS DATETIME2) AS review_answer_timestamp,
                ROW_NUMBER() OVER (
                    PARTITION BY LTRIM(RTRIM(review_id)), LTRIM(RTRIM(order_id))
                    ORDER BY TRY_CAST(NULLIF(LTRIM(RTRIM(review_answer_timestamp)), '') AS DATETIME2) DESC,
                             fecha_ingesta DESC
                ) AS rn
            FROM bronze.olist_order_reviews
            WHERE NULLIF(LTRIM(RTRIM(review_id)), '') IS NOT NULL
              AND NULLIF(LTRIM(RTRIM(order_id)), '') IS NOT NULL
        )
        INSERT INTO silver.olist_order_reviews (
            review_id, order_id, review_score, review_comment_title,
            review_comment_message, review_creation_date, review_answer_timestamp
        )
        SELECT review_id, order_id, review_score, review_comment_title,
               review_comment_message, review_creation_date, review_answer_timestamp
        FROM cte_reviews
        WHERE rn = 1
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SET @filas_cargadas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
        VALUES ('SILVER', 'silver.olist_order_reviews', @filas_origen, @filas_cargadas, @filas_rechazadas,
                DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado, mensaje_error)
        VALUES ('SILVER', 'silver.olist_order_reviews', NULL, 0, 0,
                CASE WHEN @inicio IS NULL THEN NULL ELSE DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()) END, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- -----------------------------------------------------------------
    -- 7. Productos (con traduccion de categoria en ingles)
    -- -----------------------------------------------------------------
    BEGIN TRY
        BEGIN TRANSACTION;
        SET @inicio = SYSDATETIME();
        SELECT @filas_origen = COUNT(*) FROM bronze.olist_products;

        INSERT INTO etl.dwh_rejected_rows (capa, tabla_origen, motivo_rechazo, datos_resumen)
        SELECT 'SILVER', 'bronze.olist_products',
               'product_id vacio',
               CONCAT('product_id=', product_id)
        FROM bronze.olist_products
        WHERE NULLIF(LTRIM(RTRIM(product_id)), '') IS NULL;
        SET @filas_rechazadas = @@ROWCOUNT;

        TRUNCATE TABLE silver.olist_products;
        WITH cte_prod AS (
            SELECT
                LTRIM(RTRIM(p.product_id)) AS product_id,
                COALESCE(NULLIF(LOWER(LTRIM(RTRIM(p.product_category_name))), ''), 'sin_categoria') AS product_category_name,
                COALESCE(NULLIF(LTRIM(RTRIM(t.product_category_name_english)), ''), 'uncategorized') AS product_category_english,
                TRY_CAST(NULLIF(LTRIM(RTRIM(p.product_name_lenght)), '') AS INT) AS product_name_lenght,
                TRY_CAST(NULLIF(LTRIM(RTRIM(p.product_description_lenght)), '') AS INT) AS product_description_lenght,
                TRY_CAST(NULLIF(LTRIM(RTRIM(p.product_photos_qty)), '') AS INT) AS product_photos_qty,
                TRY_CAST(NULLIF(LTRIM(RTRIM(p.product_weight_g)), '') AS DECIMAL(12,2)) AS product_weight_g,
                TRY_CAST(NULLIF(LTRIM(RTRIM(p.product_length_cm)), '') AS DECIMAL(12,2)) AS product_length_cm,
                TRY_CAST(NULLIF(LTRIM(RTRIM(p.product_height_cm)), '') AS DECIMAL(12,2)) AS product_height_cm,
                TRY_CAST(NULLIF(LTRIM(RTRIM(p.product_width_cm)), '') AS DECIMAL(12,2)) AS product_width_cm,
                ROW_NUMBER() OVER (PARTITION BY LTRIM(RTRIM(p.product_id))
                                   ORDER BY p.fecha_ingesta DESC) AS rn
            FROM bronze.olist_products p
            LEFT JOIN bronze.product_category_name_translation t
                ON LOWER(LTRIM(RTRIM(p.product_category_name))) = LOWER(LTRIM(RTRIM(t.product_category_name)))
            WHERE NULLIF(LTRIM(RTRIM(p.product_id)), '') IS NOT NULL
        )
        INSERT INTO silver.olist_products (
            product_id, product_category_name, product_category_english,
            product_name_lenght, product_description_lenght, product_photos_qty,
            product_weight_g, product_length_cm, product_height_cm, product_width_cm
        )
        SELECT product_id, product_category_name, product_category_english,
               product_name_lenght, product_description_lenght, product_photos_qty,
               product_weight_g, product_length_cm, product_height_cm, product_width_cm
        FROM cte_prod
        WHERE rn = 1
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SET @filas_cargadas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
        VALUES ('SILVER', 'silver.olist_products', @filas_origen, @filas_cargadas, @filas_rechazadas,
                DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado, mensaje_error)
        VALUES ('SILVER', 'silver.olist_products', NULL, 0, 0,
                CASE WHEN @inicio IS NULL THEN NULL ELSE DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()) END, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- -----------------------------------------------------------------
    -- 8. Vendedores
    -- -----------------------------------------------------------------
    BEGIN TRY
        BEGIN TRANSACTION;
        SET @inicio = SYSDATETIME();
        SELECT @filas_origen = COUNT(*) FROM bronze.olist_sellers;

        INSERT INTO etl.dwh_rejected_rows (capa, tabla_origen, motivo_rechazo, datos_resumen)
        SELECT 'SILVER', 'bronze.olist_sellers',
               'seller_id vacio',
               CONCAT('seller_id=', seller_id)
        FROM bronze.olist_sellers
        WHERE NULLIF(LTRIM(RTRIM(seller_id)), '') IS NULL;
        SET @filas_rechazadas = @@ROWCOUNT;

        TRUNCATE TABLE silver.olist_sellers;
        WITH cte_sellers AS (
            SELECT
                LTRIM(RTRIM(seller_id)) AS seller_id,
                NULLIF(LTRIM(RTRIM(seller_zip_code_prefix)), '') AS seller_zip_code_prefix,
                NULLIF(LOWER(LTRIM(RTRIM(seller_city))), '') AS seller_city,
                NULLIF(UPPER(LTRIM(RTRIM(seller_state))), '') AS seller_state,
                ROW_NUMBER() OVER (PARTITION BY LTRIM(RTRIM(seller_id))
                                   ORDER BY fecha_ingesta DESC) AS rn
            FROM bronze.olist_sellers
            WHERE NULLIF(LTRIM(RTRIM(seller_id)), '') IS NOT NULL
        )
        INSERT INTO silver.olist_sellers (
            seller_id, seller_zip_code_prefix, seller_city, seller_state
        )
        SELECT seller_id, seller_zip_code_prefix, seller_city, seller_state
        FROM cte_sellers
        WHERE rn = 1
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SET @filas_cargadas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
        VALUES ('SILVER', 'silver.olist_sellers', @filas_origen, @filas_cargadas, @filas_rechazadas,
                DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado, mensaje_error)
        VALUES ('SILVER', 'silver.olist_sellers', NULL, 0, 0,
                CASE WHEN @inicio IS NULL THEN NULL ELSE DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()) END, 'ERROR', ERROR_MESSAGE());
    END CATCH;
END;
GO

EXEC silver.usp_cargar_silver;

SELECT log_id, capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas,
       suma_control, duracion_ms, estado, LEFT(mensaje_error, 160) AS detalle_error
FROM etl.dwh_load_log
WHERE capa = 'SILVER'
ORDER BY log_id DESC;
GO
