USE Olist_DW;
GO

-- 1. Dimensión Tiempo
IF OBJECT_ID('gold.dim_tiempo', 'U') IS NOT NULL DROP TABLE gold.dim_tiempo;
CREATE TABLE gold.dim_tiempo (
    fecha_key       INT          NOT NULL PRIMARY KEY, -- YYYYMMDD
    fecha           DATE         NOT NULL UNIQUE,
    anio            SMALLINT     NOT NULL,
    trimestre       TINYINT      NOT NULL,
    mes             TINYINT      NOT NULL,
    nombre_mes      VARCHAR(20)  NOT NULL,
    anio_mes        CHAR(7)      NOT NULL,           -- YYYY-MM
    dia_mes         TINYINT      NOT NULL,
    dia_semana_iso  TINYINT      NOT NULL,           -- 1=Lunes .. 7=Domingo
    nombre_dia      VARCHAR(20)  NOT NULL,
    es_fin_de_semana BIT         NOT NULL
);
GO

-- 2. Dimensión Cliente
IF OBJECT_ID('gold.dim_cliente', 'U') IS NOT NULL DROP TABLE gold.dim_cliente;
CREATE TABLE gold.dim_cliente (
    cliente_sk         INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    customer_id        VARCHAR(100)      NOT NULL UNIQUE,
    customer_unique_id VARCHAR(100)      NOT NULL,
    codigo_postal      VARCHAR(20)       NULL,
    ciudad             NVARCHAR(100)     NULL,
    estado             VARCHAR(10)       NULL,
    latitud            DECIMAL(12,8)     NULL,
    longitud           DECIMAL(12,8)     NULL
);
GO

-- 3. Dimensión Producto
IF OBJECT_ID('gold.dim_producto', 'U') IS NOT NULL DROP TABLE gold.dim_producto;
CREATE TABLE gold.dim_producto (
    producto_sk           INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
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

-- 4. Dimensión Vendedor
IF OBJECT_ID('gold.dim_vendedor', 'U') IS NOT NULL DROP TABLE gold.dim_vendedor;
CREATE TABLE gold.dim_vendedor (
    vendedor_sk   INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    seller_id     VARCHAR(100)      NOT NULL UNIQUE,
    codigo_postal VARCHAR(20)       NULL,
    ciudad        NVARCHAR(100)     NULL,
    estado        VARCHAR(10)       NULL,
    latitud       DECIMAL(12,8)     NULL,
    longitud      DECIMAL(12,8)     NULL
);
GO

-- 5. Tabla de Hechos: Ventas por Ítem de Pedido
IF OBJECT_ID('gold.fact_ventas_pedido', 'U') IS NOT NULL DROP TABLE gold.fact_ventas_pedido;
CREATE TABLE gold.fact_ventas_pedido (
    order_id                  VARCHAR(100)  NOT NULL,
    order_item_id             INT           NOT NULL,
    fecha_pedido_key          INT           NULL,
    cliente_sk                INT           NULL,
    producto_sk               INT           NULL,
    vendedor_sk               INT           NULL,
    order_status              VARCHAR(30)   NOT NULL,
    fecha_compra              DATETIME2     NULL,
    fecha_entrega_cliente     DATETIME2     NULL,
    fecha_entrega_estimada    DATETIME2     NULL,
    precio_item               DECIMAL(12,2) NOT NULL DEFAULT 0,
    valor_flete               DECIMAL(12,2) NOT NULL DEFAULT 0,
    total_item                DECIMAL(12,2) NOT NULL DEFAULT 0,
    monto_pagado_pedido       DECIMAL(12,2) NOT NULL DEFAULT 0,
    cuotas_maximas_pedido     INT           NOT NULL DEFAULT 1,
    puntaje_resena_promedio   DECIMAL(4,2)  NULL,
    dias_entrega_real         INT           NULL,
    dias_retraso_vs_estimado  INT           NULL,
    entregado_a_tiempo        BIT           NULL,
    CONSTRAINT PK_gold_fact_ventas_pedido PRIMARY KEY (order_id, order_item_id),
    CONSTRAINT FK_fact_tiempo   FOREIGN KEY (fecha_pedido_key) REFERENCES gold.dim_tiempo(fecha_key),
    CONSTRAINT FK_fact_cliente  FOREIGN KEY (cliente_sk)       REFERENCES gold.dim_cliente(cliente_sk),
    CONSTRAINT FK_fact_producto FOREIGN KEY (producto_sk)      REFERENCES gold.dim_producto(producto_sk),
    CONSTRAINT FK_fact_vendedor FOREIGN KEY (vendedor_sk)      REFERENCES gold.dim_vendedor(vendedor_sk)
);
GO