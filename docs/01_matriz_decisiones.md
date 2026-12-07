# Matriz de decisiones (R1) — INF432_PF_G06

**Rubro:** comercio electrónico y logística de última milla.
**Fuentes:** Olist (9 CSV) + feriados nacionales de Brasil (JSON).
**Data Warehouse:** SQL Server, capas `bronze` / `silver` / `gold` + control `etl`.

Cada decisión define decisor, frecuencia, KPI con fórmula, pregunta analítica, datos de la capa
Oro y técnica que la apoya. Las secciones de **trazabilidad** garantizan que cada uno de los
cuatro algoritmos y cada página de Power BI apunte a una fila de esta matriz.

## Resumen

| ID | Decisión | Decisor | Frecuencia | Técnica | Página BI |
|----|----------|---------|-----------|---------|-----------|
| D1 | Pronosticar la venta semanal | Gerente Comercial | Semanal | Prophet y ARIMA (comparados) | P2 |
| D2 | Segmentar clientes para campañas | Gerente de Marketing / CRM | Trimestral | K-Means (RFM) | P3 |
| D3 | Detectar pedidos con riesgo de entrega tardía | Gerente de Operaciones / Logística | Semanal | Árbol de decisión | P4 |
| D4 | Evaluar el desempeño comercial por categoría | Gerencia General | Mensual | OLAP (ROLLUP/CUBE + ventanas) | P1 |
| D5 | Evaluar la logística y satisfacción por región | Gerente de Experiencia del Cliente | Mensual | OLAP (ventanas) | P5 |

---

## D1 — Pronóstico de venta semanal

| Campo | Detalle |
|---|---|
| **Decisión** | Planificar compras, inventario, personal y caja para las próximas 8 semanas según la venta esperada. |
| **Decisor** | Gerente Comercial. |
| **Frecuencia** | Semanal (reentrenamiento del modelo). |
| **KPI (fórmula)** | Venta semanal = `SUM(fact_pedidos.valor_total)` agrupada por semana (`dim_tiempo`). Calidad del pronóstico: `RMSE`, `MAE`, `MAPE` en el período de prueba. |
| **Pregunta analítica** | ¿Cuánto venderemos en las próximas 8 semanas y con qué margen de error? |
| **Datos Oro** | `gold.fact_pedidos`, `gold.dim_tiempo`; salidas `gold.pronostico_ventas_semanal`, `gold.metricas_pronostico`. |
| **Técnica** | **Prophet** y **ARIMA** sobre la misma serie semanal y el mismo período de prueba; descomposición de la serie; comparación contra la referencia `NAIVE`; se elige el modelo de menor error. |
| **Salida** | Pronóstico con intervalo de confianza 95 %, guardado en Oro. |

## D2 — Segmentación de clientes para campañas

| Campo | Detalle |
|---|---|
| **Decisión** | Priorizar campañas de retención/reactivación por segmento de cliente. |
| **Decisor** | Gerente de Marketing / CRM. |
| **Frecuencia** | Trimestral. |
| **KPI (fórmula)** | RFM: Recencia `R = DATEDIFF(day, MAX(fecha_compra), fecha_ref)`; Frecuencia `F = COUNT(DISTINCT order_id)`; Monetario `M = SUM(valor_total)`. Ticket = `M / F`. |
| **Pregunta analítica** | ¿Qué segmentos concentran el ingreso y cuáles requieren acción de retención? |
| **Datos Oro** | `gold.vw_mineria_cliente`, `gold.dim_cliente`; salidas `gold.segmento_cliente`, `gold.metricas_clustering`. |
| **Técnica** | **K-Means** sobre variables RFM estandarizadas; calidad con coeficiente de silueta. |
| **Salida** | Etiqueta por cliente (VIP/Recurrentes, Nuevos/activos, En riesgo/dormidos, Compra única), guardada en Oro. |

## D3 — Riesgo de entrega tardía por pedido

| Campo | Detalle |
|---|---|
| **Decisión** | Priorizar la gestión logística de los pedidos con mayor probabilidad de entregarse tarde. |
| **Decisor** | Gerente de Operaciones / Logística. |
| **Frecuencia** | Semanal. |
| **KPI (fórmula)** | % a tiempo = `SUM(entregado_a_tiempo) / COUNT(*)`; retraso medio = `AVG(dias_retraso_vs_estimado)` (evaluación operativa, no variable del modelo). |
| **Pregunta analítica** | ¿Qué pedidos tienen alta probabilidad de retraso, dado su estado, tiempo estimado y región? |
| **Datos Oro** | `gold.fact_pedidos`, `gold.fact_ventas_items`, `gold.dim_cliente`, `gold.dim_vendedor`, `gold.dim_producto`, `gold.dim_tiempo`; salidas `gold.clase_entrega`, `gold.metricas_clasificacion`. |
| **Técnica** | **Árbol de decisión** para riesgo de retraso (clase positiva = `tarde`); usa solo variables disponibles al comprar (sin `dias_entrega_real`, `dias_retraso_vs_estimado` ni reseñas). Métricas: exactitud, precisión, sensibilidad, F1 y AUC. |
| **Salida** | Clase predicha (a tiempo/tarde) y probabilidad de entrega a tiempo por pedido, guardadas en Oro. |

## D4 — Desempeño comercial por categoría

| Campo | Detalle |
|---|---|
| **Decisión** | Decidir en qué categorías y meses concentrar promociones y surtido. |
| **Decisor** | Gerencia General. |
| **Frecuencia** | Mensual. |
| **KPI (fórmula)** | Ingreso por categoría = `SUM(fact_ventas_items.total_item)`; participación = `ingreso_categoría / SUM(total)`; ticket = `SUM(total_item) / COUNT(DISTINCT order_id)`. |
| **Pregunta analítica** | ¿Qué categorías y meses concentran el mayor ingreso y cómo evolucionan? |
| **Datos Oro** | `gold.fact_ventas_items`, `gold.dim_producto`, `gold.dim_tiempo`, `gold.dim_cliente`. |
| **Técnica** | **OLAP**: `CUBE` (categoría × año) y `ROLLUP` (año/trimestre), con `RANK`, `SUM OVER` y `LAG` (consultas 1, 2, 4, 5). |
| **Salida** | Rankings y subtotales para decidir surtido y promociones. |

## D5 — Logística y satisfacción por región

| Campo | Detalle |
|---|---|
| **Decisión** | Dirigir acciones operativas a los estados/ciudades con peor entrega y satisfacción. |
| **Decisor** | Gerente de Experiencia del Cliente. |
| **Frecuencia** | Mensual. |
| **KPI (fórmula)** | % a tiempo por estado = `SUM(entregado_a_tiempo) / COUNT(*)`; puntaje promedio = `AVG(puntaje_resena_promedio)`; días de entrega = `AVG(dias_entrega_real)`. |
| **Pregunta analítica** | ¿En qué estados/ciudades la logística y la satisfacción están por debajo del promedio? |
| **Datos Oro** | `gold.fact_pedidos`, `gold.dim_cliente`, `gold.dim_tiempo`. |
| **Técnica** | **OLAP** con funciones de ventana: ranking por estado, participación de pedidos y comparación con el promedio (consultas 3, 6, 7). |
| **Salida** | Tablero por región para priorizar mejoras logísticas. |

---

## Trazabilidad de los 4 algoritmos (R6)

| Algoritmo | Decisión | Dónde escribe | Notebook |
|---|---|---|---|
| Prophet | D1 | `gold.pronostico_ventas_semanal`, `gold.metricas_pronostico` | `mineria/01_prophet.ipynb` |
| ARIMA | D1 | `gold.pronostico_ventas_semanal`, `gold.metricas_pronostico` | `mineria/02_arima_y_comparacion.ipynb` |
| K-Means | D2 | `gold.segmento_cliente`, `gold.metricas_clustering` | `mineria/03_kmeans.ipynb` |
| Árbol de decisión | D3 | `gold.clase_entrega`, `gold.metricas_clasificacion` | `mineria/04_arbol_decision.ipynb` |

## Trazabilidad de las consultas SQL (R5)

| Consulta | Contenido | Decisión |
|---|---|---|
| 1 | Evolución mensual + acumulado + variación (ventanas) | D1 / D4 |
| 2 | Top 10 categorías + ranking + % del total | D4 |
| 3 | Desempeño por estado del cliente | D5 |
| 4 | CUBE categoría × año con subtotales | D4 |
| 5 | ROLLUP año/trimestre con subtotales | D4 / D5 |
| 6 | Ranking de vendedores (RANK, % acumulado, NTILE) | D5 |
| 7 | Segmentación RFM con NTILE (vista de minería) | D2 |

## Trazabilidad de las páginas de Power BI (R7)

| Página | Contenido | Decisión |
|---|---|---|
| P1 | Resumen ejecutivo comercial (ventas, categorías, regiones) | D4 |
| P2 | Pronóstico Prophet vs ARIMA (+ intervalo y error) | D1 |
| P3 | Segmentación de clientes (K-Means / RFM) | D2 |
| P4 | Riesgo de entrega tardía (árbol de decisión) | D3 |
| P5 | Logística y satisfacción por región | D5 |

> Power BI se conecta **solo** a la capa Oro (`gold`).
