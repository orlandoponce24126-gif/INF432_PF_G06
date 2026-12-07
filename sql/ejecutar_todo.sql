-- =====================================================================
-- EJECUTAR TODO EL PIPELINE (Bronce -> Plata -> Oro)
--
-- Uso (desde la carpeta sql\ del repositorio):
--     cd sql
--     sqlcmd -S localhost -E -C -i ejecutar_todo.sql
--
-- Incluye las DOS fuentes: los 8 CSV de Olist + el JSON de feriados
-- (fuente heterogenea). La ruta de los CSV la resuelve
-- bronze.usp_cargar_bronze (default C:\sql\olist_dwh\data\raw) y la del
-- JSON bronze.usp_cargar_feriados (default ...\feriados_brasil.json).
--
-- Las rutas :r son relativas a la carpeta sql\ (directorio de trabajo).
-- =====================================================================
:on error exit

PRINT '=== 1/13 Base de datos, esquemas y tablas de control ==='
:r .\00_base_y_esquemas\01_crear_bd_esquemas_control.sql

PRINT '=== 2/13 Bronce: tablas y vistas de carga (CSV) ==='
:r .\01_bronze\01_tablas_bronze.sql

PRINT '=== 3/13 Bronce: ingesta cruda (CSV) ==='
:r .\01_bronze\02_cargar_bronze.sql

PRINT '=== 4/13 Bronce: tabla de feriados (JSON) ==='
:r .\01_bronze\03_tablas_feriados.sql

PRINT '=== 5/13 Bronce: ingesta cruda (JSON) ==='
:r .\01_bronze\04_cargar_feriados.sql

PRINT '=== 6/13 Plata: tablas (CSV) ==='
:r .\02_silver\01_tablas_silver.sql

PRINT '=== 7/13 Plata: limpieza y estandarizacion (CSV) ==='
:r .\02_silver\02_cargar_silver.sql

PRINT '=== 8/13 Plata: tabla de feriados (JSON) ==='
:r .\02_silver\03_tablas_feriados.sql

PRINT '=== 9/13 Plata: limpieza de feriados (JSON) ==='
:r .\02_silver\04_cargar_feriados.sql

PRINT '=== 10/13 Oro: modelo estrella ==='
:r .\03_gold\1_modelo_estrella_gold.sql

PRINT '=== 11/13 Oro: carga de dimensiones y hechos ==='
:r .\03_gold\02_cargar_gold.sql

PRINT '=== 12/13 Oro: documentacion (matriz de bus y diccionario) ==='
:r .\03_gold\03_documentacion_gold.sql

PRINT '=== 13/13 Consultas DSS ==='
:r .\04_consultas\01_consultas_dss.sql

PRINT '=== PIPELINE COMPLETADO ==='
GO
