USE Olist_DW;
GO

-- =====================================================================
-- bronze.usp_cargar_bronze
-- Carga cruda (sin transformar) de los 9 CSV de Olist en la capa Bronce.
--
-- * Recibe la carpeta de datos como parametro (@ruta_datos). Si no se
--   indica, usa la ruta por defecto del repositorio; asi la ruta no queda
--   fija dentro de los BULK INSERT y el script es portable.
-- * Carga a traves de las vistas bronze.vw_* que exponen SOLO las columnas
--   del CSV (BULK INSERT no admite lista de columnas). Las columnas de
--   auditoria (archivo_origen, fecha_ingesta) toman su DEFAULT.
-- * CODEPAGE 65001 porque los CSV estan en UTF-8 (acentos y emojis).
-- * Un TRY/CATCH + transaccion por tabla: si una carga falla se revierte
--   solo esa tabla y se registra el error en etl.dwh_load_log.
-- =====================================================================
CREATE OR ALTER PROCEDURE bronze.usp_cargar_bronze
    @ruta_datos NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF @ruta_datos IS NULL
        SET @ruta_datos = N'C:\sql\olist_dwh\data\raw';

    SET @ruta_datos = RTRIM(LTRIM(@ruta_datos));
    IF RIGHT(@ruta_datos, 1) <> '\'
        SET @ruta_datos = @ruta_datos + '\';

    -- Mapa: archivo CSV -> tabla base (truncate/log) -> vista de carga -> fin de linea
    DECLARE @mapa TABLE (
        orden         INT IDENTITY(1,1) PRIMARY KEY,
        archivo       NVARCHAR(200),
        tabla         NVARCHAR(200),
        vista         NVARCHAR(200),
        rowterminator VARCHAR(10)
    );

    INSERT INTO @mapa (archivo, tabla, vista, rowterminator) VALUES
    (N'olist_customers_dataset.csv',             N'bronze.olist_customers',             N'bronze.vw_olist_customers',             '0x0a'),
    (N'olist_geolocation_dataset.csv',           N'bronze.olist_geolocation',           N'bronze.vw_olist_geolocation',           '0x0a'),
    (N'olist_orders_dataset.csv',                N'bronze.olist_orders',                N'bronze.vw_olist_orders',                '0x0a'),
    (N'olist_order_items_dataset.csv',           N'bronze.olist_order_items',           N'bronze.vw_olist_order_items',           '0x0a'),
    (N'olist_order_payments_dataset.csv',        N'bronze.olist_order_payments',        N'bronze.vw_olist_order_payments',        '0x0a'),
    (N'olist_order_reviews_dataset.csv',         N'bronze.olist_order_reviews',         N'bronze.vw_olist_order_reviews',         '0x0d0a'),
    (N'olist_products_dataset.csv',              N'bronze.olist_products',              N'bronze.vw_olist_products',              '0x0a'),
    (N'olist_sellers_dataset.csv',               N'bronze.olist_sellers',               N'bronze.vw_olist_sellers',               '0x0a'),
    (N'product_category_name_translation.csv',   N'bronze.product_category_name_translation', N'bronze.vw_product_category_name_translation', '0x0d0a');

    DECLARE @i        INT = 1,
            @n        INT = (SELECT MAX(orden) FROM @mapa),
            @archivo  NVARCHAR(200),
            @tabla    NVARCHAR(200),
            @vista    NVARCHAR(200),
            @rt       VARCHAR(10),
            @ruta     NVARCHAR(600),
            @sql      NVARCHAR(MAX),
            @inicio   DATETIME2 = NULL,
            @filas    BIGINT;

    WHILE @i <= @n
    BEGIN
        SELECT @archivo = archivo, @tabla = tabla, @vista = vista, @rt = rowterminator
        FROM @mapa WHERE orden = @i;

        SET @ruta = @ruta_datos + @archivo;
        SET @filas = 0;
        SET @inicio = NULL;

        BEGIN TRY
            BEGIN TRANSACTION;

            SET @sql = N'TRUNCATE TABLE ' + @tabla + N';';
            EXEC sys.sp_executesql @sql;

            SET @inicio = SYSDATETIME();

            SET @sql =
                N'BULK INSERT ' + @vista +
                N' FROM ' + QUOTENAME(@ruta, '''') +
                N' WITH (FIRSTROW = 2, FORMAT = ''CSV'', FIELDQUOTE = ''"'',' +
                N' CODEPAGE = ''65001'', ROWTERMINATOR = ''' + @rt + N''', TABLOCK);';
            EXEC sys.sp_executesql @sql;

            SET @sql = N'SELECT @c = COUNT(*) FROM ' + @tabla + N';';
            EXEC sys.sp_executesql @sql, N'@c BIGINT OUTPUT', @c = @filas OUTPUT;

            INSERT INTO etl.dwh_load_log
                (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
            VALUES
                ('BRONZE', @tabla, @filas, @filas,
                 DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

            COMMIT TRANSACTION;
        END TRY
        BEGIN CATCH
            IF @@TRANCOUNT > 0
                ROLLBACK TRANSACTION;

            INSERT INTO etl.dwh_load_log
                (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado, mensaje_error)
            VALUES
                ('BRONZE', @tabla, NULL, 0,
                 CASE WHEN @inicio IS NULL THEN NULL ELSE DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()) END,
                 'ERROR', ERROR_MESSAGE());
        END CATCH;

        SET @i = @i + 1;
    END
END;
GO

EXEC bronze.usp_cargar_bronze;

SELECT log_id, capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado,
       LEFT(mensaje_error, 160) AS detalle_error
FROM etl.dwh_load_log
WHERE capa = 'BRONZE'
ORDER BY log_id DESC;
GO
