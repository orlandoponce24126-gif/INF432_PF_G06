USE Olist_DW;
GO

-- Fuente heterogenea 2 (feriados): tabla limpia en Plata.
-- Grano: una fila por fecha de feriado (PK), sin duplicados.
IF OBJECT_ID('silver.feriados', 'U') IS NOT NULL DROP TABLE silver.feriados;
CREATE TABLE silver.feriados (
    fecha_feriado       DATE          NOT NULL PRIMARY KEY,
    nombre              NVARCHAR(200) NOT NULL,
    fecha_procesamiento DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO
