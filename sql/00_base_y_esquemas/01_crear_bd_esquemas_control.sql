USE master;
GO

IF EXISTS (SELECT 1 FROM sys.databases WHERE name = 'Olist_DW')
BEGIN
    ALTER DATABASE Olist_DW SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE Olist_DW;
END;
GO

CREATE DATABASE Olist_DW;
GO

USE Olist_DW;
GO

-- 1. Esquemas de la arquitectura Medallón + esquema de control ETL
CREATE SCHEMA bronze;
GO
CREATE SCHEMA silver;
GO
CREATE SCHEMA gold;
GO
CREATE SCHEMA etl;
GO

-- 2. Bitácora de cargas y cifras de control por capa
CREATE TABLE etl.dwh_load_log (
    log_id           INT IDENTITY(1,1) PRIMARY KEY,
    capa             NVARCHAR(20)  NOT NULL, -- 'BRONZE', 'SILVER', 'GOLD'
    tabla_destino    NVARCHAR(128) NOT NULL,
    filas_origen     BIGINT        NULL,
    filas_cargadas   BIGINT        NOT NULL,
    filas_rechazadas BIGINT        NOT NULL DEFAULT 0,
    suma_control     DECIMAL(18,2) NULL,
    duracion_ms      INT           NULL,
    estado           NVARCHAR(20)  NOT NULL DEFAULT 'OK',
    mensaje_error    NVARCHAR(MAX) NULL,
    fecha_ejecucion  DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

-- 3. Registro de filas inválidas o rechazadas durante la limpieza/validación
CREATE TABLE etl.dwh_rejected_rows (
    reject_id      INT IDENTITY(1,1) PRIMARY KEY,
    capa           NVARCHAR(20)  NOT NULL,
    tabla_origen   NVARCHAR(128) NOT NULL,
    motivo_rechazo NVARCHAR(255) NOT NULL,
    datos_resumen  NVARCHAR(MAX) NULL,
    fecha_registro DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

-- 4. Comprobación rápida de esquemas y tablas creadas
SELECT name AS esquema_creado
FROM sys.schemas
WHERE name IN ('bronze', 'silver', 'gold', 'etl')
ORDER BY name;

SELECT TABLE_SCHEMA, TABLE_NAME
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = 'etl'
ORDER BY TABLE_NAME;
GO