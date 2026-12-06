Markdown
# INF432_PF_G06 - Sistema de Soporte a la Toma de Decisiones (Olist E-Commerce)

## Integrantes (Grupo G06)
* **Integrante 1:** Orlando Ponce Lucana (Arquitectura, Data Warehouse Bronce/Plata/Oro y Power BI)
* **Integrante 2:** Edioban Pérez león (Minería de Datos en Python, Despliegue y QA)

## Rubro y Fuente de Datos
* **Rubro:** Comercio electrónico y logística de última milla.
* **Dataset:** Brazilian E-Commerce Public Dataset by Olist (Kaggle).

## Estructura del Repositorio
* `sql/00_base_y_esquemas/`: Base de datos, esquemas y tablas de control ETL.
* `sql/01_bronze/`: Tablas y procedimiento de ingesta cruda.
* `sql/02_silver/`: Tablas depuradas y procedimiento de limpieza.
* `sql/03_gold/`: Modelo estrella, dimensiones, hechos y vistas.
* `sql/04_consultas/`: Consultas analíticas OLAP y funciones de ventana.
* `mineria/`: Notebooks de Python (Prophet, ARIMA, K-Means, Árbol de Decisión).
* `powerbi/`: Archivo `.pbix` y exportación en `.pdf`.
* `docs/`: Informe técnico, Bitácora ETL y Diapositivas.