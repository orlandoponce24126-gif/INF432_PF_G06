USE Olist_DW;
GO

-- =====================================================================
-- Documentacion del modelo ORO: matriz de bus y diccionario de datos.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Matriz de bus
--    Filas = procesos de negocio; Columnas = dimensiones.
--    1 = la dimension participa en ese proceso.
-- ---------------------------------------------------------------------
IF OBJECT_ID('gold.matriz_bus', 'U') IS NOT NULL DROP TABLE gold.matriz_bus;
CREATE TABLE gold.matriz_bus (
    proceso        VARCHAR(60)   NOT NULL PRIMARY KEY,
    grano          VARCHAR(40)   NOT NULL,
    dim_tiempo     BIT           NOT NULL,
    dim_cliente    BIT           NOT NULL,
    dim_producto   BIT           NOT NULL,
    dim_vendedor   BIT           NOT NULL,
    medidas        NVARCHAR(300) NULL,
    descripcion    NVARCHAR(300) NULL
);
GO

INSERT INTO gold.matriz_bus (proceso, grano, dim_tiempo, dim_cliente, dim_producto, dim_vendedor, medidas, descripcion) VALUES
('Ventas por item',      'item de pedido', 1, 1, 1, 1,
 'precio_item, valor_flete, total_item',
 'Cada linea de pedido vendida con su producto y vendedor.'),
('Pedidos',              'pedido',         1, 1, 0, 0,
 'valor_productos, valor_flete, valor_total, cantidad_items',
 'Cabecera de pedido con el valor total y cantidad de items.'),
('Pagos',                'pedido',         1, 1, 0, 0,
 'monto_pagado, cuotas_maximas',
 'Monto pagado y numero de cuotas por pedido (una sola vez por pedido).'),
('Resenas',              'pedido',         1, 1, 0, 0,
 'puntaje_resena_promedio',
 'Puntaje promedio de las resenas de cada pedido.'),
('Entregas / logistica', 'pedido',         1, 1, 0, 0,
 'dias_entrega_real, dias_retraso_vs_estimado, entregado_a_tiempo',
 'Tiempos de entrega y cumplimiento frente a la fecha estimada.'),
('Pronostico de ventas',    'semana x modelo', 1, 0, 0, 0,
 'valor_predicho, limite_inferior, limite_superior',
 'Serie semanal pronosticada con Prophet y ARIMA (salida de mineria).'),
('Segmentacion de clientes','cliente',         0, 1, 0, 0,
 'recencia_dias, frecuencia, monetario',
 'Segmentos RFM generados con K-Means (salida de mineria).'),
('Clasificacion de entregas','pedido',         1, 1, 0, 0,
 'probabilidad, clase_predicha',
 'Riesgo de entrega tardia por pedido con arbol de decision (salida de mineria).');
GO

-- ---------------------------------------------------------------------
-- 2. Diccionario de datos (generado desde el catalogo + descripciones)
-- ---------------------------------------------------------------------
IF OBJECT_ID('gold.diccionario_datos', 'U') IS NOT NULL DROP TABLE gold.diccionario_datos;
CREATE TABLE gold.diccionario_datos (
    tabla        SYSNAME       NOT NULL,
    columna      SYSNAME       NOT NULL,
    tipo_dato    VARCHAR(60)   NOT NULL,
    es_clave     BIT           NOT NULL DEFAULT 0,
    es_medida    BIT           NOT NULL DEFAULT 0,
    descripcion  NVARCHAR(300) NULL,
    CONSTRAINT PK_diccionario_datos PRIMARY KEY (tabla, columna)
);
GO

INSERT INTO gold.diccionario_datos (tabla, columna, tipo_dato, es_clave, es_medida, descripcion)
SELECT
    c.TABLE_SCHEMA + '.' + c.TABLE_NAME,
    c.COLUMN_NAME,
    c.DATA_TYPE +
        CASE
            WHEN c.DATA_TYPE IN ('varchar','nvarchar','char','nchar')
                 THEN '(' + CASE WHEN c.CHARACTER_MAXIMUM_LENGTH = -1 THEN 'MAX'
                                 ELSE CAST(c.CHARACTER_MAXIMUM_LENGTH AS VARCHAR(10)) END + ')'
            WHEN c.DATA_TYPE IN ('decimal','numeric')
                 THEN '(' + CAST(c.NUMERIC_PRECISION AS VARCHAR(10)) + ',' + CAST(c.NUMERIC_SCALE AS VARCHAR(10)) + ')'
            ELSE ''
        END,
    CASE WHEN c.COLUMN_NAME IN ('cliente_sk','producto_sk','vendedor_sk','fecha_key','fecha_pedido_key',
                                'order_id','order_item_id','customer_unique_id','product_id','seller_id',
                                'modelo','fecha_semana','algoritmo')
         THEN 1 ELSE 0 END,
    CASE WHEN c.COLUMN_NAME IN ('precio_item','valor_flete','total_item','valor_productos','valor_flete',
                                'valor_total','monto_pagado','cantidad_items','cuotas_maximas',
                                'puntaje_resena_promedio','dias_entrega_real','dias_retraso_vs_estimado',
                                'entregado_a_tiempo','volumen_cm3','peso_gramos',
                                'valor_real','valor_predicho','limite_inferior','limite_superior',
                                'rmse','mae','mape','r_score','f_score','m_score','frecuencia','monetario',
                                'n_clusters','silhouette','inertia','probabilidad',
                                'exactitud','precision_modelo','sensibilidad','f1')
         THEN 1 ELSE 0 END,
    CASE c.COLUMN_NAME
        WHEN 'cliente_sk'               THEN N'Clave sustituta de cliente (0 = desconocido).'
        WHEN 'producto_sk'              THEN N'Clave sustituta de producto (0 = desconocido).'
        WHEN 'vendedor_sk'              THEN N'Clave sustituta de vendedor (0 = desconocido).'
        WHEN 'fecha_key'                THEN N'Clave de fecha YYYYMMDD (0 = desconocido).'
        WHEN 'fecha_pedido_key'         THEN N'Clave de la fecha de compra del pedido (0 = desconocido).'
        WHEN 'customer_unique_id'       THEN N'Identificador del cliente real (grano de la dimension cliente).'
        WHEN 'product_id'               THEN N'Identificador natural del producto.'
        WHEN 'seller_id'                THEN N'Identificador natural del vendedor.'
        WHEN 'order_id'                 THEN N'Identificador del pedido.'
        WHEN 'order_item_id'            THEN N'Numero de linea del item dentro del pedido.'
        WHEN 'order_status'             THEN N'Estado del pedido (delivered, shipped, canceled, etc.).'
        WHEN 'precio_item'              THEN N'Precio del item.'
        WHEN 'valor_flete'              THEN N'Valor del flete del item.'
        WHEN 'total_item'               THEN N'precio_item + valor_flete.'
        WHEN 'valor_productos'          THEN N'Suma de precios de los items del pedido.'
        WHEN 'valor_total'              THEN N'Suma de precio + flete de todos los items del pedido.'
        WHEN 'monto_pagado'             THEN N'Suma de pagos del pedido (medida de grano pedido).'
        WHEN 'cuotas_maximas'           THEN N'Maximo numero de cuotas entre los pagos del pedido.'
        WHEN 'cantidad_items'           THEN N'Numero de items del pedido.'
        WHEN 'puntaje_resena_promedio'  THEN N'Promedio del puntaje de las resenas del pedido.'
        WHEN 'dias_entrega_real'        THEN N'Dias entre la compra y la entrega al cliente.'
        WHEN 'dias_retraso_vs_estimado' THEN N'Dias de diferencia entre entrega real y estimada.'
        WHEN 'entregado_a_tiempo'       THEN N'1 si se entrego en o antes de la fecha estimada, 0 si no.'
        WHEN 'fecha'                    THEN N'Fecha calendario.'
        WHEN 'anio'                     THEN N'Anio.'
        WHEN 'trimestre'                THEN N'Trimestre (1-4).'
        WHEN 'mes'                      THEN N'Mes (1-12).'
        WHEN 'nombre_mes'               THEN N'Nombre del mes.'
        WHEN 'anio_mes'                 THEN N'Anio-Mes en formato YYYY-MM.'
        WHEN 'dia_mes'                  THEN N'Dia del mes.'
        WHEN 'dia_semana_iso'           THEN N'Dia de la semana ISO (1=lunes ... 7=domingo).'
        WHEN 'nombre_dia'               THEN N'Nombre del dia de la semana.'
        WHEN 'es_fin_de_semana'         THEN N'1 si el dia es sabado o domingo.'
        WHEN 'es_feriado'               THEN N'1 si la fecha es feriado nacional (fuente JSON).'
        WHEN 'categoria_pt'             THEN N'Categoria del producto en portugues.'
        WHEN 'categoria_en'             THEN N'Categoria del producto en ingles.'
        WHEN 'volumen_cm3'              THEN N'Volumen del producto (largo x alto x ancho).'
        WHEN 'modelo'                   THEN N'Modelo de pronostico (PROPHET, ARIMA, NAIVE).'
        WHEN 'fecha_semana'             THEN N'Lunes de la semana pronosticada.'
        WHEN 'conjunto'                 THEN N'Particion: ENTRENAMIENTO, PRUEBA o FUTURO.'
        WHEN 'valor_real'               THEN N'Venta semanal real (NULL en FUTURO).'
        WHEN 'valor_predicho'           THEN N'Venta semanal pronosticada.'
        WHEN 'limite_inferior'          THEN N'Limite inferior del intervalo de confianza 95%.'
        WHEN 'limite_superior'          THEN N'Limite superior del intervalo de confianza 95%.'
        WHEN 'rmse'                     THEN N'Raiz del error cuadratico medio.'
        WHEN 'mae'                      THEN N'Error absoluto medio.'
        WHEN 'mape'                     THEN N'Error porcentual absoluto medio (%).'
        WHEN 'periodo_prueba'           THEN N'Rango de fechas usado como periodo de prueba.'
        WHEN 'cluster_id'               THEN N'Etiqueta cruda del cluster de K-Means.'
        WHEN 'segmento'                 THEN N'Segmento de negocio (VIP, Regular, Ocasional, En riesgo).'
        WHEN 'r_score'                  THEN N'Puntaje de recencia (RFM).'
        WHEN 'f_score'                  THEN N'Puntaje de frecuencia (RFM).'
        WHEN 'm_score'                  THEN N'Puntaje de monetario (RFM).'
        WHEN 'recencia_dias'            THEN N'Dias desde la ultima compra.'
        WHEN 'frecuencia'               THEN N'Numero de pedidos del cliente.'
        WHEN 'monetario'                THEN N'Venta total del cliente.'
        WHEN 'algoritmo'                THEN N'Algoritmo de mineria asociado.'
        WHEN 'n_clusters'               THEN N'Numero de clusters usados.'
        WHEN 'silhouette'               THEN N'Coeficiente de silueta (calidad del clustering).'
        WHEN 'inertia'                  THEN N'Inercia (suma de distancias intra-cluster).'
        WHEN 'clase_predicha'           THEN N'1 si el modelo predice entrega a tiempo, 0 si no.'
        WHEN 'probabilidad'             THEN N'Probabilidad estimada de entrega a tiempo.'
        WHEN 'clase_real'               THEN N'Valor real de entrega a tiempo (para evaluacion).'
        WHEN 'exactitud'                THEN N'Exactitud del clasificador.'
        WHEN 'precision_modelo'         THEN N'Precision del clasificador.'
        WHEN 'sensibilidad'             THEN N'Sensibilidad / recall del clasificador.'
        WHEN 'f1'                       THEN N'Medida F1 del clasificador.'
        WHEN 'matriz_confusion'         THEN N'Matriz de confusion (TP, FP, FN, TN).'
        WHEN 'fecha_generacion'         THEN N'Momento en que el notebook genero el resultado.'
        ELSE N'Atributo ' + c.COLUMN_NAME + N'.'
    END
FROM INFORMATION_SCHEMA.COLUMNS c
WHERE c.TABLE_SCHEMA = 'gold'
  AND c.TABLE_NAME IN ('dim_tiempo','dim_cliente','dim_producto','dim_vendedor',
                       'fact_ventas_items','fact_pedidos',
                       'pronostico_ventas_semanal','metricas_pronostico',
                       'segmento_cliente','metricas_clustering',
                       'clase_entrega','metricas_clasificacion');
GO

SELECT * FROM gold.matriz_bus ORDER BY proceso;

SELECT tabla, columna, tipo_dato, es_clave, es_medida, descripcion
FROM gold.diccionario_datos
WHERE es_clave = 1 OR es_medida = 1
ORDER BY tabla, columna;
GO
