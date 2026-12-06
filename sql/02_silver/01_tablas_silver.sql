USE Olist_DW;
GO

-- 1. Clientes (sin duplicados por customer_id)
IF OBJECT_ID('silver.olist_customers', 'U') IS NOT NULL DROP TABLE silver.olist_customers;
CREATE TABLE silver.olist_customers (
    customer_id              VARCHAR(100)  NOT NULL PRIMARY KEY,
    customer_unique_id       VARCHAR(100)  NOT NULL,
    customer_zip_code_prefix VARCHAR(20)   NULL,
    customer_city            NVARCHAR(100) NULL,
    customer_state           VARCHAR(10)   NULL,
    fecha_procesamiento      DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

-- 2. Geolocalización (agregada/limpia por zip_code_prefix para evitar explosión en joins)
IF OBJECT_ID('silver.olist_geolocation', 'U') IS NOT NULL DROP TABLE silver.olist_geolocation;
CREATE TABLE silver.olist_geolocation (
    geolocation_zip_code_prefix VARCHAR(20)   NOT NULL PRIMARY KEY,
    geolocation_lat             DECIMAL(12,8) NULL,
    geolocation_lng             DECIMAL(12,8) NULL,
    geolocation_city            NVARCHAR(100) NULL,
    geolocation_state           VARCHAR(10)   NULL,
    fecha_procesamiento         DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

-- 3. Pedidos
IF OBJECT_ID('silver.olist_orders', 'U') IS NOT NULL DROP TABLE silver.olist_orders;
CREATE TABLE silver.olist_orders (
    order_id                      VARCHAR(100) NOT NULL PRIMARY KEY,
    customer_id                   VARCHAR(100) NOT NULL,
    order_status                  VARCHAR(30)  NOT NULL,
    order_purchase_timestamp      DATETIME2    NULL,
    order_approved_at             DATETIME2    NULL,
    order_delivered_carrier_date  DATETIME2    NULL,
    order_delivered_customer_date DATETIME2    NULL,
    order_estimated_delivery_date DATETIME2    NULL,
    fecha_procesamiento           DATETIME2    NOT NULL DEFAULT SYSDATETIME()
);
GO

-- 4. Ítems de pedido
IF OBJECT_ID('silver.olist_order_items', 'U') IS NOT NULL DROP TABLE silver.olist_order_items;
CREATE TABLE silver.olist_order_items (
    order_id            VARCHAR(100)  NOT NULL,
    order_item_id       INT           NOT NULL,
    product_id          VARCHAR(100)  NOT NULL,
    seller_id           VARCHAR(100)  NOT NULL,
    shipping_limit_date DATETIME2     NULL,
    price               DECIMAL(12,2) NOT NULL DEFAULT 0,
    freight_value       DECIMAL(12,2) NOT NULL DEFAULT 0,
    fecha_procesamiento DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT PK_silver_order_items PRIMARY KEY (order_id, order_item_id)
);
GO

-- 5. Pagos de pedido
IF OBJECT_ID('silver.olist_order_payments', 'U') IS NOT NULL DROP TABLE silver.olist_order_payments;
CREATE TABLE silver.olist_order_payments (
    order_id             VARCHAR(100)  NOT NULL,
    payment_sequential   INT           NOT NULL,
    payment_type         VARCHAR(40)   NOT NULL,
    payment_installments INT           NOT NULL DEFAULT 1,
    payment_value        DECIMAL(12,2) NOT NULL DEFAULT 0,
    fecha_procesamiento  DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT PK_silver_order_payments PRIMARY KEY (order_id, payment_sequential)
);
GO

-- 6. Reseñas de pedido (puede haber más de una reseña por order_id, se deduplica por review_id + order_id)
IF OBJECT_ID('silver.olist_order_reviews', 'U') IS NOT NULL DROP TABLE silver.olist_order_reviews;
CREATE TABLE silver.olist_order_reviews (
    review_id               VARCHAR(100)  NOT NULL,
    order_id                VARCHAR(100)  NOT NULL,
    review_score            TINYINT       NULL,
    review_comment_title    NVARCHAR(255) NULL,
    review_comment_message  NVARCHAR(MAX) NULL,
    review_creation_date    DATETIME2     NULL,
    review_answer_timestamp DATETIME2     NULL,
    fecha_procesamiento     DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT PK_silver_order_reviews PRIMARY KEY (review_id, order_id)
);
GO

-- 7. Productos (con categoría en portugués y traducción en inglés)
IF OBJECT_ID('silver.olist_products', 'U') IS NOT NULL DROP TABLE silver.olist_products;
CREATE TABLE silver.olist_products (
    product_id                 VARCHAR(100)  NOT NULL PRIMARY KEY,
    product_category_name      NVARCHAR(120) NULL,
    product_category_english   NVARCHAR(120) NULL,
    product_name_lenght        INT           NULL,
    product_description_lenght INT           NULL,
    product_photos_qty         INT           NULL,
    product_weight_g           DECIMAL(12,2) NULL,
    product_length_cm          DECIMAL(12,2) NULL,
    product_height_cm          DECIMAL(12,2) NULL,
    product_width_cm           DECIMAL(12,2) NULL,
    fecha_procesamiento        DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

-- 8. Vendedores
IF OBJECT_ID('silver.olist_sellers', 'U') IS NOT NULL DROP TABLE silver.olist_sellers;
CREATE TABLE silver.olist_sellers (
    seller_id              VARCHAR(100)  NOT NULL PRIMARY KEY,
    seller_zip_code_prefix VARCHAR(20)   NULL,
    seller_city            NVARCHAR(100) NULL,
    seller_state           VARCHAR(10)   NULL,
    fecha_procesamiento    DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO