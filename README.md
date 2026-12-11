# INF432_PF_G06 - Sistema de Soporte a la Toma de Decisiones (Olist E-Commerce)

Proyecto de Data Warehouse sobre el *Brazilian E-Commerce Public Dataset by Olist* (Kaggle)
y una segunda fuente heterogénea (JSON de feriados nacionales de Brasil), organizado en tres
capas (Bronce, Plata, Oro) sobre SQL Server, con consultas analíticas (ROLLUP/CUBE, funciones
de ventana) y vistas preparadas para minería de datos.

## Integrantes (Grupo G06)
* **Integrante 1:** Orlando Ponce Lucana (Arquitectura, Data Warehouse Bronce/Plata/Oro y Power BI)
* **Integrante 2:** Edioban Pérez León (Minería de Datos en Python, Despliegue y QA)

## Rubro y Fuentes de Datos
* **Rubro:** Comercio electrónico y logística de última milla.
* **Fuente 1 (CSV):** Brazilian E-Commerce Public Dataset by Olist (Kaggle)  https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce , 9 archivos CSV en
  `data/raw/` (operación comercial y logística).
* **Fuente 2 (JSON, heterogénea):** feriados nacionales de Brasil 2016-2018
  (`data/raw/feriados_brasil.json`, formato JSON/UTF-16), que enriquece la dimensión de tiempo
  con `es_feriado`. Referencia: BrasilAPI - Feriados Nacionais.

## Estructura del Repositorio
* `sql/ejecutar_todo.sql`: orquestador que reconstruye todo el pipeline en orden.
* `sql/00_base_y_esquemas/`: base de datos, esquemas y tablas de control ETL.
* `sql/01_bronze/`: tablas, vistas de carga, `bronze.usp_cargar_bronze` (CSV) y
  `bronze.usp_cargar_feriados` (JSON).
* `sql/02_silver/`: tablas depuradas, `silver.usp_cargar_silver` (CSV) y
  `silver.usp_cargar_feriados` (JSON).
* `sql/03_gold/`: modelo estrella (`1_modelo_estrella_gold.sql`), carga
  (`02_cargar_gold.sql`) y documentación (`03_documentacion_gold.sql`: matriz de bus y
  diccionario de datos).
* `sql/04_consultas/`: vistas de minería y consultas analíticas DSS.
* `mineria/`: notebooks de Python (Prophet, ARIMA, K-Means, Árbol de Decisión).
* `powerbi/`: archivo `.pbix` y exportación en `.pdf`.
* `docs/`: informe técnico, bitácora ETL y diapositivas. Incluye
  `01_matriz_decisiones.md` (R1: 5 decisiones con decisor, frecuencia, KPI, datos Oro, técnica y
  trazabilidad de algoritmos, consultas y páginas de Power BI).

## Requisitos
* SQL Server (probado en SQL Server 2025 local, instancia `localhost`).
* `sqlcmd` disponible en el PATH.
* Permiso de lectura del servicio SQL Server sobre la carpeta `data/raw/` (CSV y JSON).
* Python 3.12 con las versiones fijadas en `mineria/requirements.txt` (pandas 2.2.3,
  prophet 1.1.7, cmdstanpy 1.3.2, etc.) para ejecutar los notebooks de minería.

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

### Minería (Python)
Con la capa Oro cargada, instalar dependencias y ejecutar los cuatro notebooks en orden:

```powershell
cd mineria
python -m pip install -r requirements.txt
python _ejecutar_notebooks.py
```

Los notebooks leen **solo** `gold`, son re-ejecutables (`DELETE` + `INSERT`) y repueblan las
seis tablas de resultados. Las versiones están fijadas para evitar incompatibilidades de
Prophet con pandas/CmdStan; `dw.preparar_prophet()` ajusta el wheel de Windows.

### Rutas de los archivos
Las rutas son parámetros de cada procedimiento (valores por defecto en `C:\sql\olist_dwh\data\raw`):

```sql
EXEC bronze.usp_cargar_bronze   @ruta_datos = N'D:\datos\olist';
EXEC bronze.usp_cargar_feriados @ruta_json  = N'D:\datos\olist\feriados_brasil.json';
```

No se usa una ruta relativa porque `BULK INSERT` y `OPENROWSET(BULK)` las resuelven contra el
directorio de trabajo del servicio de SQL Server (no contra el repositorio) y fallarían. Por eso
la ruta se pasa como parámetro explícito.

> El JSON de feriados está en **UTF-16** a propósito: se lee con
> `OPENROWSET(BULK ... SINGLE_NCLOB)` para preservar los acentos del portugués (un UTF-8 leído
> como `varchar` produciría mojibake).

## Capas

### Bronce (datos crudos)
* Tablas `bronze.olist_*` con columnas de texto en `NVARCHAR` (preservan acentos y emojis).
* Vistas `bronze.vw_*` que exponen solo las columnas del CSV; las columnas de auditoría
  (`archivo_origen`, `fecha_ingesta`) se llenan con `DEFAULT`.
* `bronze.usp_cargar_bronze`: `BULK INSERT` dinámico, `CODEPAGE 65001`, terminador de línea
  por archivo (LF y CRLF), `TRY/CATCH` y transacción por tabla, bitácora en `etl.dwh_load_log`.
* `bronze.feriados` + `bronze.usp_cargar_feriados`: fuente JSON cruda, leída con
  `OPENROWSET(BULK ... SINGLE_NCLOB)` + `OPENJSON` (sin transformar).

### Plata (datos limpios)
* `silver.olist_*` con `TRIM`, `TRY_CAST`, estandarización y deduplicación.
* `silver.usp_cargar_silver`: `TRY/CATCH` y transacción por tabla; los valores inválidos se
  **rechazan** (no se convierten a 0) y se registran en `etl.dwh_rejected_rows`.
* Georreferencia agregada por código postal (no se cuentan como rechazos).
* `silver.feriados`: fechas `dd/mm/yyyy` convertidas con `TRY_CONVERT` (estilo 103), nombres
  normalizados y duplicados por fecha eliminados; las fechas inválidas se registran como rechazo.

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
* `dim_tiempo.es_feriado` se deriva de `silver.feriados` (dimensión conformada por dos fuentes).
* `gold.matriz_bus` y `gold.diccionario_datos` documentan el modelo.
* Tablas de **resultados de minería** (las llenan los notebooks leyendo solo de Oro y las
  consume Power BI):
  * Pronóstico (D1): `gold.pronostico_ventas_semanal`, `gold.metricas_pronostico`.
  * Segmentación (D2): `gold.segmento_cliente`, `gold.metricas_clustering`.
  * Clasificación (D3): `gold.clase_entrega`, `gold.metricas_clasificacion`.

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
| `silver.feriados` | 27 (desde 28 crudos: 1 duplicado eliminado) |
| `gold.fact_ventas_items` | 112.101 |
| `gold.fact_pedidos` | 98.199 |
| `gold.dim_cliente` | 96.097 (96.096 + desconocido) |
| `gold.dim_producto` | 32.952 (32.951 + desconocido) |
| `gold.dim_vendedor` | 3.096 (3.095 + desconocido) |
| `gold.dim_tiempo` | 803 (incluye `es_feriado` desde la fuente JSON) |

Reconciliación: `SUM(fact_pedidos.valor_total)` = `SUM(fact_ventas_items.total_item)` =
**15.735.527,03**; `SUM(fact_pedidos.monto_pagado)` = **15.738.221,95** (grano pedido).
Las tres capas terminan con estado `OK` y 0 filas rechazadas (el duplicado de feriados se
elimina por la regla de deduplicación, no como rechazo). Las cargas son re-ejecutables: se
verificó una recarga completa sin recrear la base y los conteos, sumas y claves sustitutas se
mantienen estables.

### Resultados de minería (canónicos)
Serie de trabajo: **86 semanas** (74 de entrenamiento + 12 de prueba, 2018-06-04 a 2018-08-20)
y 8 semanas futuras pronosticadas.

| Modelo | RMSE | MAE | MAPE | Observación |
|---|---:|---:|---:|---|
| ARIMA(0,1,0) | 55.320,50 | 47.255,60 | 20,33 % | **Elegido** (menor RMSE) |
| Prophet | 84.265,70 | 66.982,54 | 34,15 % | Cobertura IC95 = 58 % |
| NAIVE | 64.306,39 | 54.757,72 | 21,59 % | Referencia |

| Técnica | Resultado |
|---|---|
| K-Means | k=4, silueta=0,3671; 94.983 clientes: Nuevos/activos 36.444, Compra única 28.122, En riesgo 27.530, VIP 2.887 |
| Árbol de decisión | exactitud=0,7298, precisión=0,1550, sensibilidad=0,6714, F1=0,2518, AUC=0,7583 (clase positiva = `tarde`); 29.825 pedidos en riesgo alto |

## Notas
* Fuentes heterogéneas cubiertas: 9 CSV (Olist) + 1 JSON (feriados).
* La serie temporal útil cubre 20 meses (ene-2017 a ago-2018): **86 semanas** en la ventana
  limpia usada por los modelos (74 de entrenamiento + 12 de prueba), tras descartar la cola de
  bajo volumen; supera el mínimo de 36 períodos, aunque la estacionalidad anual queda limitada
  (< 2 años) y debe justificarse en el informe.
