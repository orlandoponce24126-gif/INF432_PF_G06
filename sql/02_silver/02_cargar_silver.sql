USE Olist_DW;
GO

CREATE OR ALTER PROCEDURE silver.usp_cargar_silver
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @inicio DATETIME2;
    DECLARE @filas_origen BIGINT;
    DECLARE @filas_cargadas BIGINT;
    DECLARE @filas_rechazadas BIGINT;
    DECLARE @suma_control DECIMAL(18,2);

    -- Limpiar rechazos previos de SILVER antes de reprocesar
    DELETE FROM etl.dwh_rejected_rows WHERE capa = 'SILVER';

    -- 1. Clientes (deduplicado por customer_id)
    SET @inicio = SYSDATETIME();
    SELECT @filas_origen = COUNT(*) FROM bronze.olist_customers;

    TRUNCATE TABLE silver.olist_customers;
    WITH cte_clientes AS (
        SELECT
            LTRIM(RTRIM(customer_id)) AS customer_id,
            LTRIM(RTRIM(customer_unique_id)) AS customer_unique_id,
            NULLIF(LTRIM(RTRIM(customer_zip_code_prefix)), '') AS customer_zip_code_prefix,
            NULLIF(LOWER(LTRIM(RTRIM(customer_city))), '') AS customer_city,
            NULLIF(UPPER(LTRIM(RTRIM(customer_state))), '') AS customer_state,
            ROW_NUMBER() OVER (PARTITION BY LTRIM(RTRIM(customer_id)) ORDER BY fecha_ingesta DESC) AS rn
        FROM bronze.olist_customers
        WHERE NULLIF(LTRIM(RTRIM(customer_id)), '') IS NOT NULL
          AND NULLIF(LTRIM(RTRIM(customer_unique_id)), '') IS NOT NULL
    )
    INSERT INTO silver.olist_customers (
        customer_id, customer_unique_id, customer_zip_code_prefix, customer_city, customer_state
    )
    SELECT
        customer_id, customer_unique_id, customer_zip_code_prefix, customer_city, customer_state
    FROM cte_clientes
    WHERE rn = 1;

    SET @filas_cargadas = @@ROWCOUNT;
    SET @filas_rechazadas = @filas_origen - @filas_cargadas;
    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
    VALUES ('SILVER', 'silver.olist_customers', @filas_origen, @filas_cargadas, @filas_rechazadas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

    -- 2. Geolocalización (promedio de lat/lng por zip_code_prefix)
    SET @inicio = SYSDATETIME();
    SELECT @filas_origen = COUNT(*) FROM bronze.olist_geolocation;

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
    SELECT
        zip_prefix, geolocation_lat, geolocation_lng, geolocation_city, geolocation_state
    FROM cte_geo_agg;

    SET @filas_cargadas = @@ROWCOUNT;
    SET @filas_rechazadas = @filas_origen - @filas_cargadas;
    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
    VALUES ('SILVER', 'silver.olist_geolocation', @filas_origen, @filas_cargadas, @filas_rechazadas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

    -- 3. Pedidos
    SET @inicio = SYSDATETIME();
    SELECT @filas_origen = COUNT(*) FROM bronze.olist_orders;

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
            ROW_NUMBER() OVER (PARTITION BY LTRIM(RTRIM(order_id)) ORDER BY fecha_ingesta DESC) AS rn
        FROM bronze.olist_orders
        WHERE NULLIF(LTRIM(RTRIM(order_id)), '') IS NOT NULL
          AND NULLIF(LTRIM(RTRIM(customer_id)), '') IS NOT NULL
    )
    INSERT INTO silver.olist_orders (
        order_id, customer_id, order_status,
        order_purchase_timestamp, order_approved_at,
        order_delivered_carrier_date, order_delivered_customer_date, order_estimated_delivery_date
    )
    SELECT
        order_id, customer_id, order_status,
        order_purchase_timestamp, order_approved_at,
        order_delivered_carrier_date, order_delivered_customer_date, order_estimated_delivery_date
    FROM cte_pedidos
    WHERE rn = 1;

    SET @filas_cargadas = @@ROWCOUNT;
    SET @filas_rechazadas = @filas_origen - @filas_cargadas;
    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
    VALUES ('SILVER', 'silver.olist_orders', @filas_origen, @filas_cargadas, @filas_rechazadas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

    -- 4. Ítems de pedido (rechaza precios o fletes negativos)
    SET @inicio = SYSDATETIME();
    SELECT @filas_origen = COUNT(*) FROM bronze.olist_order_items;

    INSERT INTO etl.dwh_rejected_rows (capa, tabla_origen, motivo_rechazo, datos_resumen)
    SELECT
        'SILVER',
        'bronze.olist_order_items',
        'Precio o flete negativo o inválido',
        CONCAT('order_id=', order_id, ', item=', order_item_id, ', price=', price, ', freight=', freight_value)
    FROM bronze.olist_order_items
    WHERE TRY_CAST(price AS DECIMAL(12,2)) < 0
       OR TRY_CAST(freight_value AS DECIMAL(12,2)) < 0;

    TRUNCATE TABLE silver.olist_order_items;
    WITH cte_items AS (
        SELECT
            LTRIM(RTRIM(order_id)) AS order_id,
            TRY_CAST(LTRIM(RTRIM(order_item_id)) AS INT) AS order_item_id,
            LTRIM(RTRIM(product_id)) AS product_id,
            LTRIM(RTRIM(seller_id)) AS seller_id,
            TRY_CAST(NULLIF(LTRIM(RTRIM(shipping_limit_date)), '') AS DATETIME2) AS shipping_limit_date,
            COALESCE(TRY_CAST(NULLIF(LTRIM(RTRIM(price)), '') AS DECIMAL(12,2)), 0) AS price,
            COALESCE(TRY_CAST(NULLIF(LTRIM(RTRIM(freight_value)), '') AS DECIMAL(12,2)), 0) AS freight_value,
            ROW_NUMBER() OVER (
                PARTITION BY LTRIM(RTRIM(order_id)), TRY_CAST(LTRIM(RTRIM(order_item_id)) AS INT)
                ORDER BY fecha_ingesta DESC
            ) AS rn
        FROM bronze.olist_order_items
        WHERE NULLIF(LTRIM(RTRIM(order_id)), '') IS NOT NULL
          AND TRY_CAST(LTRIM(RTRIM(order_item_id)) AS INT) IS NOT NULL
          AND NULLIF(LTRIM(RTRIM(product_id)), '') IS NOT NULL
          AND NULLIF(LTRIM(RTRIM(seller_id)), '') IS NOT NULL
          AND COALESCE(TRY_CAST(NULLIF(LTRIM(RTRIM(price)), '') AS DECIMAL(12,2)), 0) >= 0
          AND COALESCE(TRY_CAST(NULLIF(LTRIM(RTRIM(freight_value)), '') AS DECIMAL(12,2)), 0) >= 0
    )
    INSERT INTO silver.olist_order_items (
        order_id, order_item_id, product_id, seller_id, shipping_limit_date, price, freight_value
    )
    SELECT
        order_id, order_item_id, product_id, seller_id, shipping_limit_date, price, freight_value
    FROM cte_items
    WHERE rn = 1;

    SET @filas_cargadas = @@ROWCOUNT;
    SET @filas_rechazadas = @filas_origen - @filas_cargadas;
    SELECT @suma_control = COALESCE(SUM(price + freight_value), 0) FROM silver.olist_order_items;

    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, suma_control, duracion_ms, estado)
    VALUES ('SILVER', 'silver.olist_order_items', @filas_origen, @filas_cargadas, @filas_rechazadas, @suma_control, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

    -- 5. Pagos de pedido
    SET @inicio = SYSDATETIME();
    SELECT @filas_origen = COUNT(*) FROM bronze.olist_order_payments;

    TRUNCATE TABLE silver.olist_order_payments;
    WITH cte_pagos AS (
        SELECT
            LTRIM(RTRIM(order_id)) AS order_id,
            TRY_CAST(LTRIM(RTRIM(payment_sequential)) AS INT) AS payment_sequential,
            COALESCE(NULLIF(LOWER(LTRIM(RTRIM(payment_type))), ''), 'not_defined') AS payment_type,
            COALESCE(TRY_CAST(NULLIF(LTRIM(RTRIM(payment_installments)), '') AS INT), 1) AS payment_installments,
            COALESCE(TRY_CAST(NULLIF(LTRIM(RTRIM(payment_value)), '') AS DECIMAL(12,2)), 0) AS payment_value,
            ROW_NUMBER() OVER (
                PARTITION BY LTRIM(RTRIM(order_id)), TRY_CAST(LTRIM(RTRIM(payment_sequential)) AS INT)
                ORDER BY fecha_ingesta DESC
            ) AS rn
        FROM bronze.olist_order_payments
        WHERE NULLIF(LTRIM(RTRIM(order_id)), '') IS NOT NULL
          AND TRY_CAST(LTRIM(RTRIM(payment_sequential)) AS INT) IS NOT NULL
          AND COALESCE(TRY_CAST(NULLIF(LTRIM(RTRIM(payment_value)), '') AS DECIMAL(12,2)), 0) >= 0
    )
    INSERT INTO silver.olist_order_payments (
        order_id, payment_sequential, payment_type, payment_installments, payment_value
    )
    SELECT
        order_id, payment_sequential, payment_type, payment_installments, payment_value
    FROM cte_pagos
    WHERE rn = 1;

    SET @filas_cargadas = @@ROWCOUNT;
    SET @filas_rechazadas = @filas_origen - @filas_cargadas;
    SELECT @suma_control = COALESCE(SUM(payment_value), 0) FROM silver.olist_order_payments;

    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, suma_control, duracion_ms, estado)
    VALUES ('SILVER', 'silver.olist_order_payments', @filas_origen, @filas_cargadas, @filas_rechazadas, @suma_control, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

    -- 6. Reseñas de pedido
    SET @inicio = SYSDATETIME();
    SELECT @filas_origen = COUNT(*) FROM bronze.olist_order_reviews;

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
                ORDER BY TRY_CAST(NULLIF(LTRIM(RTRIM(review_answer_timestamp)), '') AS DATETIME2) DESC, fecha_ingesta DESC
            ) AS rn
        FROM bronze.olist_order_reviews
        WHERE NULLIF(LTRIM(RTRIM(review_id)), '') IS NOT NULL
          AND NULLIF(LTRIM(RTRIM(order_id)), '') IS NOT NULL
    )
    INSERT INTO silver.olist_order_reviews (
        review_id, order_id, review_score, review_comment_title,
        review_comment_message, review_creation_date, review_answer_timestamp
    )
    SELECT
        review_id, order_id, review_score, review_comment_title,
        review_comment_message, review_creation_date, review_answer_timestamp
    FROM cte_reviews
    WHERE rn = 1;

    SET @filas_cargadas = @@ROWCOUNT;
    SET @filas_rechazadas = @filas_origen - @filas_cargadas;
    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
    VALUES ('SILVER', 'silver.olist_order_reviews', @filas_origen, @filas_cargadas, @filas_rechazadas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

    -- 7. Productos (con traducción de categoría)
    SET @inicio = SYSDATETIME();
    SELECT @filas_origen = COUNT(*) FROM bronze.olist_products;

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
            ROW_NUMBER() OVER (PARTITION BY LTRIM(RTRIM(p.product_id)) ORDER BY p.fecha_ingesta DESC) AS rn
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
    SELECT
        product_id, product_category_name, product_category_english,
        product_name_lenght, product_description_lenght, product_photos_qty,
        product_weight_g, product_length_cm, product_height_cm, product_width_cm
    FROM cte_prod
    WHERE rn = 1;

    SET @filas_cargadas = @@ROWCOUNT;
    SET @filas_rechazadas = @filas_origen - @filas_cargadas;
    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
    VALUES ('SILVER', 'silver.olist_products', @filas_origen, @filas_cargadas, @filas_rechazadas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

    -- 8. Vendedores
    SET @inicio = SYSDATETIME();
    SELECT @filas_origen = COUNT(*) FROM bronze.olist_sellers;

    TRUNCATE TABLE silver.olist_sellers;
    WITH cte_sellers AS (
        SELECT
            LTRIM(RTRIM(seller_id)) AS seller_id,
            NULLIF(LTRIM(RTRIM(seller_zip_code_prefix)), '') AS seller_zip_code_prefix,
            NULLIF(LOWER(LTRIM(RTRIM(seller_city))), '') AS seller_city,
            NULLIF(UPPER(LTRIM(RTRIM(seller_state))), '') AS seller_state,
            ROW_NUMBER() OVER (PARTITION BY LTRIM(RTRIM(seller_id)) ORDER BY fecha_ingesta DESC) AS rn
        FROM bronze.olist_sellers
        WHERE NULLIF(LTRIM(RTRIM(seller_id)), '') IS NOT NULL
    )
    INSERT INTO silver.olist_sellers (
        seller_id, seller_zip_code_prefix, seller_city, seller_state
    )
    SELECT
        seller_id, seller_zip_code_prefix, seller_city, seller_state
    FROM cte_sellers
    WHERE rn = 1;

    SET @filas_cargadas = @@ROWCOUNT;
    SET @filas_rechazadas = @filas_origen - @filas_cargadas;
    INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
    VALUES ('SILVER', 'silver.olist_sellers', @filas_origen, @filas_cargadas, @filas_rechazadas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
END;
GO

EXEC silver.usp_cargar_silver;

SELECT log_id, capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, suma_control, duracion_ms, estado
FROM etl.dwh_load_log
WHERE capa = 'SILVER'
ORDER BY log_id;
GO