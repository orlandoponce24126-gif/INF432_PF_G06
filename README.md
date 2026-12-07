# INF432_PF_G06 - Sistema de Soporte a la Toma de Decisiones (Olist E-Commerce)

Proyecto de Data Warehouse sobre el *Brazilian E-Commerce Public Dataset by Olist* (Kaggle),
organizado en tres capas (Bronce, Plata, Oro) sobre SQL Server, con consultas analíticas
(ROLLUP/CUBE, funciones de ventana) y vistas preparadas para minería de datos.

## Integrantes (Grupo G06)
* **Integrante 1:** Orlando Ponce Lucana (Arquitectura, Data Warehouse Bronce/Plata/Oro y Power BI)
* **Integrante 2:** Edioban Pérez León (Minería de Datos en Python, Despliegue y QA)

## Rubro y Fuente de Datos
* **Rubro:** Comercio electrónico y logística de última milla.
* **Dataset:** Brazilian E-Commerce Public Dataset by Olist (Kaggle), 9 archivos CSV en `data/raw/`.

## Estructura del Repositorio
* `sql/ejecutar_todo.sql`: orquestador que reconstruye todo el pipeline en orden.
* `sql/00_base_y_esquemas/`: base de datos, esquemas y tablas de control ETL.
* `sql/01_bronze/`: tablas, vistas de carga y `bronze.usp_cargar_bronze`.
* `sql/02_silver/`: tablas depuradas y `silver.usp_cargar_silver`.
* `sql/03_gold/`: modelo estrella (`1_modelo_estrella_gold.sql`), carga
  (`02_cargar_gold.sql`) y documentación (`03_documentacion_gold.sql`: matriz de bus y
  diccionario de datos).
* `sql/04_consultas/`: vistas de minería y consultas analíticas DSS.
* `mineria/`: notebooks de Python (Prophet, ARIMA, K-Means, Árbol de Decisión).
* `powerbi/`: archivo `.pbix` y exportación en `.pdf`.
* `docs/`: informe técnico, bitácora ETL y diapositivas.

## Requisitos
* SQL Server (probado en SQL Server 2025 local, instancia `localhost`).
* `sqlcmd` disponible en el PATH.
* Permiso de lectura del servicio SQL Server sobre la carpeta de los CSV.

## Ejecución
Ejecutar **desde la carpeta `sql\`** (las rutas `:r` del orquestador son relativas a ella):

```powershell
cd sql
sqlcmd -S localhost -E -C -b -i ejecutar_todo.sql
```

* `-E` autenticación de Windows, `-C` confía en el certificado del servidor, `-b` detiene
  la ejecución ante el primer error.
* El script `00_base_y_esquemas/01_crear_bd_esquemas_control.sql` **elimina y recrea** la
  base `Olist_DW`; úsalo solo para una reconstrucción completa.

### Ruta de los CSV
La ruta es un parámetro del procedimiento (valor por defecto `C:\sql\olist_dwh\data\raw`):

```sql
EXEC bronze.usp_cargar_bronze @ruta_datos = N'D:\datos\olist';
```

No se usa una ruta relativa porque `BULK INSERT` la resuelve contra el directorio de trabajo
del servicio de SQL Server (no contra el repositorio) y fallaría. Por eso la ruta se pasa como
parámetro explícito.

## Capas

### Bronce (datos crudos)
* Tablas `bronze.olist_*` con columnas de texto en `NVARCHAR` (preservan acentos y emojis).
* Vistas `bronze.vw_*` que exponen solo las columnas del CSV; las columnas de auditoría
  (`archivo_origen`, `fecha_ingesta`) se llenan con `DEFAULT`.
* `bronze.usp_cargar_bronze`: `BULK INSERT` dinámico, `CODEPAGE 65001`, terminador de línea
  por archivo (LF y CRLF), `TRY/CATCH` y transacción por tabla, bitácora en `etl.dwh_load_log`.

### Plata (datos limpios)
* `silver.olist_*` con `TRIM`, `TRY_CAST`, estandarización y deduplicación.
* `silver.usp_cargar_silver`: `TRY/CATCH` y transacción por tabla; los valores inválidos se
  **rechazan** (no se convierten a 0) y se registran en `etl.dwh_rejected_rows`.
* Georreferencia agregada por código postal (no se cuentan como rechazos).

### Oro (modelo estrella)
* Dimensiones SCD tipo 1 con `MERGE` (claves sustitutas estables entre recargas):
  `dim_tiempo`, `dim_cliente` (grano `customer_unique_id`), `dim_producto`, `dim_vendedor`.
* Cada dimensión tiene el **miembro desconocido** (`sk = 0`; `fecha_key = 0` en tiempo);
  las claves foráneas son `NOT NULL`.
* Dos hechos para evitar doble conteo:
  * `fact_ventas_items`: una fila por ítem de pedido (medidas de ítem).
  * `fact_pedidos`: una fila por pedido (pagos, cuotas, puntaje, entregas).
* Se excluyen los pedidos `canceled` y `unavailable`.
* Índices no clúster sobre las claves foráneas y fechas.
* `gold.matriz_bus` y `gold.diccionario_datos` documentan el modelo.

### Consultas
`sql/04_consultas/01_consultas_dss.sql` crea tres vistas de minería
(`gold.vw_mineria_cliente`, `vw_mineria_pedido`, `vw_mineria_item`) y ejecuta:
evolución mensual con ventanas, top de categorías, desempeño por estado, CUBE
categoría × año, ROLLUP año/trimestre, ranking de vendedores, segmentación RFM y auditoría.

## Resultados de la carga (dataset completo)

| Tabla | Filas |
|---|---|
| `silver.olist_customers` | 99.441 |
| `silver.olist_geolocation` | 19.015 (agregada por código postal) |
| `silver.olist_orders` | 99.441 |
| `silver.olist_order_items` | 112.650 |
| `silver.olist_order_payments` | 103.886 |
| `silver.olist_order_reviews` | 99.224 |
| `silver.olist_products` | 32.951 |
| `silver.olist_sellers` | 3.095 |
| `gold.fact_ventas_items` | 112.101 |
| `gold.fact_pedidos` | 98.199 |
| `gold.dim_cliente` | 96.097 (96.096 + desconocido) |
| `gold.dim_producto` | 32.952 (32.951 + desconocido) |
| `gold.dim_vendedor` | 3.096 (3.095 + desconocido) |
| `gold.dim_tiempo` | 803 |

Reconciliación: `SUM(fact_pedidos.valor_total)` = `SUM(fact_ventas_items.total_item)` =
**15.735.527,03**; `SUM(fact_pedidos.monto_pagado)` = **15.738.221,95** (grano pedido).
Las tres capas terminan con estado `OK` y 0 filas rechazadas.

## Notas
* La serie temporal útil cubre 20 meses (ene-2017 a ago-2018); revisar con el docente el
  mínimo de períodos para Prophet/ARIMA.
* El dataset son 9 CSV del mismo formato; evaluar agregar una fuente de otro tipo para
  cumplir el requisito de fuentes heterogéneas.
