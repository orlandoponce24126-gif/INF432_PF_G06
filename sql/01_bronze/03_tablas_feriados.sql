USE Olist_DW;
GO

-- =====================================================================
-- Fuente heterogenea 2: feriados nacionales de Brasil en JSON.
-- Bronce guarda el dato crudo tal como viene (texto), sin transformar.
-- (El JSON se guarda en UTF-16 para leerlo con OPENROWSET SINGLE_NCLOB
--  y preservar los acentos del portugues.)
-- =====================================================================

IF OBJECT_ID('bronze.feriados', 'U') IS NOT NULL DROP TABLE bronze.feriados;
CREATE TABLE bronze.feriados (
    data_texto     NVARCHAR(30)  NULL,
    nome           NVARCHAR(200) NULL,
    archivo_origen VARCHAR(128)  NOT NULL DEFAULT 'feriados_brasil.json',
    fecha_ingesta  DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO
