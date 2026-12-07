-- =====================================================================
-- EJECUTAR TODO EL PIPELINE (Bronce -> Plata -> Oro)
--
-- Uso (desde la carpeta sql\ del repositorio):
--     cd sql
--     sqlcmd -S localhost -E -C -i ejecutar_todo.sql
--
-- La ruta de los CSV la resuelve bronze.usp_cargar_bronze con su valor
-- por defecto (C:\sql\olist_dwh\data\raw). Para otra ubicacion, ejecutar:
--     EXEC bronze.usp_cargar_bronze @ruta_datos = N'..\data\raw';
--
-- Las rutas :r son relativas a la carpeta sql\ (directorio de trabajo).
-- =====================================================================
:on error exit

PRINT '=== 1/8 Base de datos, esquemas y tablas de control ==='
:r .\00_base_y_esquemas\01_crear_bd_esquemas_control.sql

PRINT '=== 2/8 Bronce: tablas y vistas de carga ==='
:r .\01_bronze\01_tablas_bronze.sql

PRINT '=== 3/8 Bronce: ingesta cruda ==='
:r .\01_bronze\02_cargar_bronze.sql

PRINT '=== 4/8 Plata: tablas ==='
:r .\02_silver\01_tablas_silver.sql

PRINT '=== 5/8 Plata: limpieza y estandarizacion ==='
:r .\02_silver\02_cargar_silver.sql

PRINT '=== 6/8 Oro: modelo estrella ==='
:r .\03_gold\1_modelo_estrella_gold.sql

PRINT '=== 7/8 Oro: carga de dimensiones y hechos ==='
:r .\03_gold\02_cargar_gold.sql

PRINT '=== 8/8 Oro: documentacion (matriz de bus y diccionario) ==='
:r .\03_gold\03_documentacion_gold.sql

PRINT '=== Consultas DSS ==='
:r .\04_consultas\01_consultas_dss.sql

PRINT '=== PIPELINE COMPLETADO ==='
GO
