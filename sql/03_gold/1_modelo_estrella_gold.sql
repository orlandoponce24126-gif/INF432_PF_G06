USE Olist_DW;
GO

-- =====================================================================
-- Modelo estrella ORO (Olist)
--
-- GRANO DE LOS HECHOS (declarado):
--   * gold.fact_ventas_items : UNA fila por ITEM de pedido
--                              (order_id, order_item_id).
--     Medidas de grano item: precio_item, valor_flete, total_item.
--   * gold.fact_pedidos      : UNA fila por PEDIDO (order_id).
--     Medidas de grano pedido: valor_productos, valor_flete, valor_total,
--     monto_pagado, cuotas_maximas, puntaje_resena_promedio, dias de
--     entrega/retraso, entregado_a_tiempo.
--   Separar los hechos evita el doble conteo de medidas de pedido que se
--   repetian en cada item.
--
-- DIMENSIONES: SCD tipo 1 cargadas con MERGE (claves sustitutas estables).
-- Cada dimension tiene el miembro desconocido con sk = 0 (fecha_key = 0
-- para dim_tiempo) para no dejar claves foraneas en NULL.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. Eliminar primero los hechos y luego las dimensiones (por FKs)
-- ---------------------------------------------------------------------
IF OBJECT_ID('gold.fact_ventas_items', 'U') IS NOT NULL DROP TABLE gold.fact_ventas_items;
IF OBJECT_ID('gold.fact_pedidos', 'U')      IS NOT NULL DROP TABLE gold.fact_pedidos;
IF OBJECT_ID('gold.fact_ventas_pedido', 'U') IS NOT NULL DROP TABLE gold.fact_ventas_pedido;
-- Resultados de mineria (los llenan los notebooks; se recrean en cada build)
IF OBJECT_ID('gold.pronostico_ventas_semanal', 'U') IS NOT NULL DROP TABLE gold.pronostico_ventas_semanal;
IF OBJECT_ID('gold.metricas_pronostico', 'U')       IS NOT NULL DROP TABLE gold.metricas_pronostico;
IF OBJECT_ID('gold.segmento_cliente', 'U')           IS NOT NULL DROP TABLE gold.segmento_cliente;
IF OBJECT_ID('gold.metricas_clustering', 'U')        IS NOT NULL DROP TABLE gold.metricas_clustering;
IF OBJECT_ID('gold.clase_entrega', 'U')              IS NOT NULL DROP TABLE gold.clase_entrega;
IF OBJECT_ID('gold.metricas_clasificacion', 'U')     IS NOT NULL DROP TABLE gold.metricas_clasificacion;
IF OBJECT_ID('gold.dim_tiempo', 'U')    IS NOT NULL DROP TABLE gold.dim_tiempo;
IF OBJECT_ID('gold.dim_cliente', 'U')   IS NOT NULL DROP TABLE gold.dim_cliente;
IF OBJECT_ID('gold.dim_producto', 'U')  IS NOT NULL DROP TABLE gold.dim_producto;
IF OBJECT_ID('gold.dim_vendedor', 'U')  IS NOT NULL DROP TABLE gold.dim_vendedor;
GO

-- ---------------------------------------------------------------------
-- 1. Dimension Tiempo (grano: un dia). PK fecha_key = YYYYMMDD
-- ---------------------------------------------------------------------
CREATE TABLE gold.dim_tiempo (
    fecha_key        INT          NOT NULL PRIMARY KEY, -- YYYYMMDD (0 = desconocido)
    fecha            DATE         NOT NULL UNIQUE,
    anio             SMALLINT     NOT NULL,
    trimestre        TINYINT      NOT NULL,
    mes              TINYINT      NOT NULL,
    nombre_mes       VARCHAR(20)  NOT NULL,
    anio_mes         CHAR(7)      NOT NULL,             -- YYYY-MM
    dia_mes          TINYINT      NOT NULL,
    dia_semana_iso   TINYINT      NOT NULL,             -- 1=Lunes .. 7=Domingo
    nombre_dia       VARCHAR(20)  NOT NULL,
    es_fin_de_semana BIT          NOT NULL,
    es_feriado       BIT          NOT NULL DEFAULT 0   -- 1 si es feriado (fuente JSON)
);
GO

-- ---------------------------------------------------------------------
-- 2. Dimension Cliente (grano: customer_unique_id -> cliente real)
-- ---------------------------------------------------------------------
CREATE TABLE gold.dim_cliente (
    cliente_sk         INT IDENTITY(1,1) NOT NULL PRIMARY KEY, -- 0 = desconocido
    customer_unique_id VARCHAR(100)      NOT NULL UNIQUE,
    codigo_postal      VARCHAR(20)       NULL,
    ciudad             NVARCHAR(100)     NULL,
    estado             VARCHAR(10)       NULL,
    latitud            DECIMAL(12,8)     NULL,
    longitud           DECIMAL(12,8)     NULL
);
GO

-- ---------------------------------------------------------------------
-- 3. Dimension Producto (grano: product_id)
-- ---------------------------------------------------------------------
CREATE TABLE gold.dim_producto (
    producto_sk           INT IDENTITY(1,1) NOT NULL PRIMARY KEY, -- 0 = desconocido
    product_id            VARCHAR(100)      NOT NULL UNIQUE,
    categoria_pt          NVARCHAR(120)     NULL,
    categoria_en          NVARCHAR(120)     NULL,
    cantidad_fotos        INT               NULL,
    peso_gramos           DECIMAL(12,2)     NULL,
    longitud_cm           DECIMAL(12,2)     NULL,
    altura_cm             DECIMAL(12,2)     NULL,
    ancho_cm              DECIMAL(12,2)     NULL,
    volumen_cm3           DECIMAL(18,2)     NULL
);
GO

-- ---------------------------------------------------------------------
-- 4. Dimension Vendedor (grano: seller_id)
-- ---------------------------------------------------------------------
CREATE TABLE gold.dim_vendedor (
    vendedor_sk   INT IDENTITY(1,1) NOT NULL PRIMARY KEY, -- 0 = desconocido
    seller_id     VARCHAR(100)      NOT NULL UNIQUE,
    codigo_postal VARCHAR(20)       NULL,
    ciudad        NVARCHAR(100)     NULL,
    estado        VARCHAR(10)       NULL,
    latitud       DECIMAL(12,8)     NULL,
    longitud      DECIMAL(12,8)     NULL
);
GO

-- ---------------------------------------------------------------------
-- 5. Hecho de items (grano: item de pedido). Solo medidas de item.
-- ---------------------------------------------------------------------
CREATE TABLE gold.fact_ventas_items (
    order_id          VARCHAR(100)  NOT NULL,
    order_item_id     INT           NOT NULL,
    fecha_pedido_key  INT           NOT NULL DEFAULT 0,
    cliente_sk        INT           NOT NULL DEFAULT 0,
    producto_sk       INT           NOT NULL DEFAULT 0,
    vendedor_sk       INT           NOT NULL DEFAULT 0,
    order_status      VARCHAR(30)   NOT NULL,
    precio_item       DECIMAL(12,2) NOT NULL DEFAULT 0,
    valor_flete       DECIMAL(12,2) NOT NULL DEFAULT 0,
    total_item        DECIMAL(12,2) NOT NULL DEFAULT 0,
    CONSTRAINT PK_fact_ventas_items PRIMARY KEY (order_id, order_item_id),
    CONSTRAINT FK_items_tiempo   FOREIGN KEY (fecha_pedido_key) REFERENCES gold.dim_tiempo(fecha_key),
    CONSTRAINT FK_items_cliente  FOREIGN KEY (cliente_sk)       REFERENCES gold.dim_cliente(cliente_sk),
    CONSTRAINT FK_items_producto FOREIGN KEY (producto_sk)      REFERENCES gold.dim_producto(producto_sk),
    CONSTRAINT FK_items_vendedor FOREIGN KEY (vendedor_sk)      REFERENCES gold.dim_vendedor(vendedor_sk)
);
GO
CREATE NONCLUSTERED INDEX IX_fact_items_tiempo   ON gold.fact_ventas_items (fecha_pedido_key);
CREATE NONCLUSTERED INDEX IX_fact_items_cliente  ON gold.fact_ventas_items (cliente_sk);
CREATE NONCLUSTERED INDEX IX_fact_items_producto ON gold.fact_ventas_items (producto_sk);
CREATE NONCLUSTERED INDEX IX_fact_items_vendedor ON gold.fact_ventas_items (vendedor_sk);
GO

-- ---------------------------------------------------------------------
-- 6. Hecho de pedidos (grano: pedido). Medidas de pedido en su grano.
-- ---------------------------------------------------------------------
CREATE TABLE gold.fact_pedidos (
    order_id                  VARCHAR(100)  NOT NULL PRIMARY KEY,
    fecha_pedido_key          INT           NOT NULL DEFAULT 0,
    cliente_sk                INT           NOT NULL DEFAULT 0,
    order_status              VARCHAR(30)   NOT NULL,
    fecha_compra              DATETIME2     NULL,
    fecha_entrega_cliente     DATETIME2     NULL,
    fecha_entrega_estimada    DATETIME2     NULL,
    cantidad_items            INT           NOT NULL DEFAULT 0,
    valor_productos           DECIMAL(12,2) NOT NULL DEFAULT 0,
    valor_flete               DECIMAL(12,2) NOT NULL DEFAULT 0,
    valor_total               DECIMAL(12,2) NOT NULL DEFAULT 0,
    monto_pagado              DECIMAL(12,2) NOT NULL DEFAULT 0,
    cuotas_maximas            INT           NOT NULL DEFAULT 1,
    puntaje_resena_promedio   DECIMAL(4,2)  NULL,
    dias_entrega_real         INT           NULL,
    dias_retraso_vs_estimado  INT           NULL,
    entregado_a_tiempo        BIT           NULL,
    CONSTRAINT FK_pedidos_tiempo  FOREIGN KEY (fecha_pedido_key) REFERENCES gold.dim_tiempo(fecha_key),
    CONSTRAINT FK_pedidos_cliente FOREIGN KEY (cliente_sk)       REFERENCES gold.dim_cliente(cliente_sk)
);
GO
CREATE NONCLUSTERED INDEX IX_fact_pedidos_tiempo  ON gold.fact_pedidos (fecha_pedido_key);
CREATE NONCLUSTERED INDEX IX_fact_pedidos_cliente ON gold.fact_pedidos (cliente_sk);
CREATE NONCLUSTERED INDEX IX_fact_pedidos_estado  ON gold.fact_pedidos (order_status);
GO

-- ---------------------------------------------------------------------
-- 7. Tablas de RESULTADOS DE MINERIA (grano declarado)
--    Las llenan los notebooks leyendo SOLO de Oro; Power BI las consume.
--    Son tablas de salida (no forman parte del esquema estrella), por eso
--    no llevan FK a las dimensiones.
-- ---------------------------------------------------------------------

-- 7.1 Pronostico semanal (Prophet / ARIMA / referencia NAIVE)
--     Grano: una fila por modelo + semana.
IF OBJECT_ID('gold.pronostico_ventas_semanal', 'U') IS NOT NULL DROP TABLE gold.pronostico_ventas_semanal;
CREATE TABLE gold.pronostico_ventas_semanal (
    modelo           VARCHAR(20)   NOT NULL,   -- PROPHET, ARIMA, NAIVE
    fecha_semana     DATE          NOT NULL,   -- lunes de la semana
    conjunto         VARCHAR(15)   NOT NULL,   -- ENTRENAMIENTO, PRUEBA, FUTURO
    valor_real       DECIMAL(18,2) NULL,       -- NULL en FUTURO
    valor_predicho   DECIMAL(18,2) NOT NULL,
    limite_inferior  DECIMAL(18,2) NULL,       -- intervalo de confianza 95%
    limite_superior  DECIMAL(18,2) NULL,
    fecha_generacion DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT PK_pronostico_ventas_semanal PRIMARY KEY (modelo, fecha_semana)
);
GO

-- 7.2 Metricas de error del pronostico (RMSE/MAE/MAPE) por modelo
IF OBJECT_ID('gold.metricas_pronostico', 'U') IS NOT NULL DROP TABLE gold.metricas_pronostico;
CREATE TABLE gold.metricas_pronostico (
    modelo           VARCHAR(20)   NOT NULL PRIMARY KEY,  -- PROPHET, ARIMA, NAIVE
    rmse             DECIMAL(18,4) NULL,
    mae              DECIMAL(18,4) NULL,
    mape             DECIMAL(10,4) NULL,                  -- porcentaje
    periodo_prueba   VARCHAR(50)   NULL,                  -- ej. 2018-06-04..2018-09-03
    fecha_generacion DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

-- 7.3 Segmentacion de clientes (K-Means sobre RFM)
--     Grano: una fila por cliente.
IF OBJECT_ID('gold.segmento_cliente', 'U') IS NOT NULL DROP TABLE gold.segmento_cliente;
CREATE TABLE gold.segmento_cliente (
    cliente_sk         INT           NOT NULL PRIMARY KEY,
    customer_unique_id VARCHAR(100)  NOT NULL,
    cluster_id         INT           NULL,       -- etiqueta cruda de K-Means
    segmento           VARCHAR(40)   NOT NULL,   -- VIP, Regular, Ocasional, En riesgo
    r_score            TINYINT       NULL,
    f_score            TINYINT       NULL,
    m_score            TINYINT       NULL,
    recencia_dias      INT           NULL,
    frecuencia         INT           NULL,
    monetario          DECIMAL(18,2) NULL,
    fecha_generacion   DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE NONCLUSTERED INDEX IX_segmento_cliente_segmento ON gold.segmento_cliente (segmento);
GO

-- 7.4 Metricas del clustering
IF OBJECT_ID('gold.metricas_clustering', 'U') IS NOT NULL DROP TABLE gold.metricas_clustering;
CREATE TABLE gold.metricas_clustering (
    algoritmo        VARCHAR(40)   NOT NULL PRIMARY KEY,  -- KMEANS
    n_clusters       INT           NULL,
    silhouette       DECIMAL(8,4)  NULL,
    inertia          DECIMAL(18,4) NULL,
    fecha_generacion DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

-- 7.5 Clasificacion de entregas (arbol de decision / kNN)
--     Grano: una fila por pedido.
IF OBJECT_ID('gold.clase_entrega', 'U') IS NOT NULL DROP TABLE gold.clase_entrega;
CREATE TABLE gold.clase_entrega (
    order_id         VARCHAR(100) NOT NULL PRIMARY KEY,
    clase_predicha   BIT          NOT NULL,   -- 1 = entregado a tiempo
    probabilidad     DECIMAL(6,4) NULL,
    clase_real       BIT          NULL,
    fecha_generacion DATETIME2    NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE NONCLUSTERED INDEX IX_clase_entrega_clase ON gold.clase_entrega (clase_predicha);
GO

-- 7.6 Metricas de clasificacion
IF OBJECT_ID('gold.metricas_clasificacion', 'U') IS NOT NULL DROP TABLE gold.metricas_clasificacion;
CREATE TABLE gold.metricas_clasificacion (
    algoritmo         VARCHAR(40)   NOT NULL PRIMARY KEY,  -- ARBOL_DECISION, KNN
    exactitud         DECIMAL(8,4)  NULL,
    precision_modelo  DECIMAL(8,4)  NULL,
    sensibilidad      DECIMAL(8,4)  NULL,                  -- recall
    f1                DECIMAL(8,4)  NULL,
    matriz_confusion  NVARCHAR(200) NULL,
    fecha_generacion  DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO
