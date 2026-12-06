USE Olist_DW;
GO

CREATE OR ALTER PROCEDURE bronze.usp_cargar_bronze
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @inicio DATETIME2;
    DECLARE @filas  BIGINT;

    -- 1. Clientes
    BEGIN TRY
        SET @inicio = SYSDATETIME();
        TRUNCATE TABLE bronze.olist_customers;
        BULK INSERT bronze.olist_customers
        FROM 'C:\sql\olist_dwh\data\raw\olist_customers_dataset.csv'
        WITH (FIRSTROW = 2, FORMAT = 'CSV', FIELDQUOTE = '"', ROWTERMINATOR = '0x0a', TABLOCK);
        SET @filas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('BRONZE', 'bronze.olist_customers', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
    END TRY
    BEGIN CATCH
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_cargadas, estado, mensaje_error)
        VALUES ('BRONZE', 'bronze.olist_customers', 0, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- 2. Geolocalización
    BEGIN TRY
        SET @inicio = SYSDATETIME();
        TRUNCATE TABLE bronze.olist_geolocation;
        BULK INSERT bronze.olist_geolocation
        FROM 'C:\sql\olist_dwh\data\raw\olist_geolocation_dataset.csv'
        WITH (FIRSTROW = 2, FORMAT = 'CSV', FIELDQUOTE = '"', ROWTERMINATOR = '0x0a', TABLOCK);
        SET @filas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('BRONZE', 'bronze.olist_geolocation', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
    END TRY
    BEGIN CATCH
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_cargadas, estado, mensaje_error)
        VALUES ('BRONZE', 'bronze.olist_geolocation', 0, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- 3. Pedidos
    BEGIN TRY
        SET @inicio = SYSDATETIME();
        TRUNCATE TABLE bronze.olist_orders;
        BULK INSERT bronze.olist_orders
        FROM 'C:\sql\olist_dwh\data\raw\olist_orders_dataset.csv'
        WITH (FIRSTROW = 2, FORMAT = 'CSV', FIELDQUOTE = '"', ROWTERMINATOR = '0x0a', TABLOCK);
        SET @filas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('BRONZE', 'bronze.olist_orders', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
    END TRY
    BEGIN CATCH
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_cargadas, estado, mensaje_error)
        VALUES ('BRONZE', 'bronze.olist_orders', 0, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- 4. Ítems de pedido
    BEGIN TRY
        SET @inicio = SYSDATETIME();
        TRUNCATE TABLE bronze.olist_order_items;
        BULK INSERT bronze.olist_order_items
        FROM 'C:\sql\olist_dwh\data\raw\olist_order_items_dataset.csv'
        WITH (FIRSTROW = 2, FORMAT = 'CSV', FIELDQUOTE = '"', ROWTERMINATOR = '0x0a', TABLOCK);
        SET @filas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('BRONZE', 'bronze.olist_order_items', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
    END TRY
    BEGIN CATCH
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_cargadas, estado, mensaje_error)
        VALUES ('BRONZE', 'bronze.olist_order_items', 0, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- 5. Pagos de pedido
    BEGIN TRY
        SET @inicio = SYSDATETIME();
        TRUNCATE TABLE bronze.olist_order_payments;
        BULK INSERT bronze.olist_order_payments
        FROM 'C:\sql\olist_dwh\data\raw\olist_order_payments_dataset.csv'
        WITH (FIRSTROW = 2, FORMAT = 'CSV', FIELDQUOTE = '"', ROWTERMINATOR = '0x0a', TABLOCK);
        SET @filas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('BRONZE', 'bronze.olist_order_payments', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
    END TRY
    BEGIN CATCH
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_cargadas, estado, mensaje_error)
        VALUES ('BRONZE', 'bronze.olist_order_payments', 0, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- 6. Reseñas de pedido
    BEGIN TRY
        SET @inicio = SYSDATETIME();
        TRUNCATE TABLE bronze.olist_order_reviews;
        BULK INSERT bronze.olist_order_reviews
        FROM 'C:\sql\olist_dwh\data\raw\olist_order_reviews_dataset.csv'
        WITH (FIRSTROW = 2, FORMAT = 'CSV', FIELDQUOTE = '"', ROWTERMINATOR = '0x0a', TABLOCK);
        SET @filas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('BRONZE', 'bronze.olist_order_reviews', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
    END TRY
    BEGIN CATCH
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_cargadas, estado, mensaje_error)
        VALUES ('BRONZE', 'bronze.olist_order_reviews', 0, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- 7. Productos
    BEGIN TRY
        SET @inicio = SYSDATETIME();
        TRUNCATE TABLE bronze.olist_products;
        BULK INSERT bronze.olist_products
        FROM 'C:\sql\olist_dwh\data\raw\olist_products_dataset.csv'
        WITH (FIRSTROW = 2, FORMAT = 'CSV', FIELDQUOTE = '"', ROWTERMINATOR = '0x0a', TABLOCK);
        SET @filas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('BRONZE', 'bronze.olist_products', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
    END TRY
    BEGIN CATCH
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_cargadas, estado, mensaje_error)
        VALUES ('BRONZE', 'bronze.olist_products', 0, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- 8. Vendedores
    BEGIN TRY
        SET @inicio = SYSDATETIME();
        TRUNCATE TABLE bronze.olist_sellers;
        BULK INSERT bronze.olist_sellers
        FROM 'C:\sql\olist_dwh\data\raw\olist_sellers_dataset.csv'
        WITH (FIRSTROW = 2, FORMAT = 'CSV', FIELDQUOTE = '"', ROWTERMINATOR = '0x0a', TABLOCK);
        SET @filas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('BRONZE', 'bronze.olist_sellers', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
    END TRY
    BEGIN CATCH
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_cargadas, estado, mensaje_error)
        VALUES ('BRONZE', 'bronze.olist_sellers', 0, 'ERROR', ERROR_MESSAGE());
    END CATCH;

    -- 9. Traducción de categorías
    BEGIN TRY
        SET @inicio = SYSDATETIME();
        TRUNCATE TABLE bronze.product_category_name_translation;
        BULK INSERT bronze.product_category_name_translation
        FROM 'C:\sql\olist_dwh\data\raw\product_category_name_translation.csv'
        WITH (FIRSTROW = 2, FORMAT = 'CSV', FIELDQUOTE = '"', ROWTERMINATOR = '0x0a', TABLOCK);
        SET @filas = @@ROWCOUNT;
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('BRONZE', 'bronze.product_category_name_translation', @filas, @filas, DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');
    END TRY
    BEGIN CATCH
        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_cargadas, estado, mensaje_error)
        VALUES ('BRONZE', 'bronze.product_category_name_translation', 0, 'ERROR', ERROR_MESSAGE());
    END CATCH;
END;
GO

EXEC bronze.usp_cargar_bronze;

SELECT log_id, capa, tabla_destino, filas_cargadas, duracion_ms, estado, LEFT(mensaje_error, 120) AS detalle_error
FROM etl.dwh_load_log
ORDER BY log_id;
GO