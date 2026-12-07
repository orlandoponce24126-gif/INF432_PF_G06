USE Olist_DW;
GO

-- =====================================================================
-- silver.usp_cargar_feriados
-- Limpieza de la fuente JSON de feriados (Bronce -> Plata).
--
--  * Convierte data_texto (dd/mm/yyyy) a DATE con TRY_CONVERT (estilo 103).
--  * Estandariza el nombre: TRIM + colapsa espacios internos.
--  * Elimina duplicados por fecha (regla latest-wins: se conserva la
--    version ingerida mas recientemente).
--  * Registra en etl.dwh_rejected_rows las fechas invalidas (no se
--    convierten silenciosamente a NULL/0).
--  * TRY/CATCH + transaccion: si falla no deja la tabla vacia.
-- =====================================================================
CREATE OR ALTER PROCEDURE silver.usp_cargar_feriados
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @inicio           DATETIME2,
            @filas_origen     BIGINT,
            @filas_cargadas   BIGINT,
            @filas_rechazadas BIGINT;

    DELETE FROM etl.dwh_rejected_rows
    WHERE capa = 'SILVER' AND tabla_origen = 'bronze.feriados';

    BEGIN TRY
        BEGIN TRANSACTION;
        SET @inicio = SYSDATETIME();
        SELECT @filas_origen = COUNT(*) FROM bronze.feriados;

        INSERT INTO etl.dwh_rejected_rows (capa, tabla_origen, motivo_rechazo, datos_resumen)
        SELECT 'SILVER', 'bronze.feriados',
               'Fecha de feriado no valida (esperado dd/mm/yyyy)',
               CONCAT('data=', data_texto, ', nome=', nome)
        FROM bronze.feriados
        WHERE TRY_CONVERT(DATE, NULLIF(LTRIM(RTRIM(data_texto)), ''), 103) IS NULL;
        SET @filas_rechazadas = @@ROWCOUNT;

        TRUNCATE TABLE silver.feriados;
        WITH cte_feriados AS (
            SELECT
                TRY_CONVERT(DATE, NULLIF(LTRIM(RTRIM(data_texto)), ''), 103) AS fecha_feriado,
                COALESCE(
                    NULLIF(REPLACE(REPLACE(LTRIM(RTRIM(nome)), '  ', ' '), '  ', ' '), ''),
                    N'Feriado'
                ) AS nombre,
                fecha_ingesta,
                ROW_NUMBER() OVER (
                    PARTITION BY TRY_CONVERT(DATE, NULLIF(LTRIM(RTRIM(data_texto)), ''), 103)
                    ORDER BY fecha_ingesta DESC
                ) AS rn
            FROM bronze.feriados
            WHERE TRY_CONVERT(DATE, NULLIF(LTRIM(RTRIM(data_texto)), ''), 103) IS NOT NULL
        )
        INSERT INTO silver.feriados (fecha_feriado, nombre)
        SELECT fecha_feriado, nombre
        FROM cte_feriados
        WHERE rn = 1
        OPTION (MAXDOP 1, MAX_GRANT_PERCENT = 50, MIN_GRANT_PERCENT = 0);

        SET @filas_cargadas = @@ROWCOUNT;

        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado)
        VALUES ('SILVER', 'silver.feriados', @filas_origen, @filas_cargadas, @filas_rechazadas,
                DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()), 'OK');

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

        INSERT INTO etl.dwh_load_log (capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas, duracion_ms, estado, mensaje_error)
        VALUES ('SILVER', 'silver.feriados', NULL, 0, 0,
                CASE WHEN @inicio IS NULL THEN NULL ELSE DATEDIFF(MILLISECOND, @inicio, SYSDATETIME()) END,
                'ERROR', ERROR_MESSAGE());
    END CATCH;
END;
GO

EXEC silver.usp_cargar_feriados;

SELECT log_id, capa, tabla_destino, filas_origen, filas_cargadas, filas_rechazadas,
       duracion_ms, estado, LEFT(mensaje_error, 160) AS detalle_error
FROM etl.dwh_load_log
WHERE capa = 'SILVER' AND tabla_destino = 'silver.feriados'
ORDER BY log_id DESC;
GO
