USE Olist_DW;
GO

-- =====================================================================
-- bronze.usp_cargar_feriados
-- Carga cruda de la fuente JSON (feriados nacionales de Brasil).
--
-- * Fuente heterogenea: a diferencia de Olist (CSV), este origen es JSON.
-- * Se lee con OPENROWSET(BULK ... SINGLE_NCLOB) + OPENJSON. El archivo
--   esta en UTF-16 para que SINGLE_NCLOB preserve los acentos.
-- * OPENROWSET no acepta variables en la ruta: se arma con SQL dinamico
--   y la ruta se pasa como parametro (@ruta_json).
-- * NO se transforma nada: data_texto y nome se guardan crudos.
-- =====================================================================
CREATE OR ALTER PROCEDURE bronze.usp_cargar_feriados
    @ruta_json NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF @ruta_json IS NULL
        SET @ruta_json = N'C:\sql\olist_dwh\data\raw\feriados_brasil.json';

    SET @ruta_json = LTRIM(RTRIM(@ruta_json));

    DECLARE @inicio DATETIME2 = NULL,
            @filas  BIGINT,
            @sql    NVARCHAR(MAX);

    BEGIN TRY
        BEGIN TRANSACTION;

        TRUNCATE TABLE bronze.feriados;
        SET @inicio = SYSDATETIME();

        SET @sql = N'
            INSERT INTO bronze.feriados (data_texto, nome)
            SELECT j.data, j.nome
            FROM OPENROWSET(BULK N''' + REPLACE(@ruta_json, '''', '''''') + N''', SINGLE_NCLOB) AS f
            CROSS APPLY OPENJSON(f.BulkColumn, N''$.feriados'')
            WITH (
                data NVARCHAR(30)  N''$.data'',
                nome NVARCHAR(200) N''$.nome''
            ) AS j;';
        EXEC sys.sp_executesql @sql;

        SELECT @filas = COUNT(*) FROM bronze.feriados;

        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
        VALUES ('BRONZE', 'bronze.feriados', @filas, @filas,
                DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado, mensaje_error)
        VALUES ('BRONZE', 'bronze.feriados', NULL, 0,
                CASE WHEN @inicio IS NULL THEN NULL ELSE DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()) END,
                'ERROR', ERROR_MESSAGE());
    END CATCH;
END;
GO

EXEC bronze.usp_cargar_feriados;

SELECT log_id, capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado,
       LEFT(mensaje_error, 160) AS detalle_error
FROM etl.dwh_load_log
WHERE capa = 'BRONZE' AND tabla_destino = 'bronze.feriados'
ORDER BY log_id DESC;
GO
