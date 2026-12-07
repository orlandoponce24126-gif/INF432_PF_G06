USE Olist_DW;
GO

-- =====================================================================
-- Capa BRONZE: copia cruda (sin transformar) de cada fuente CSV.
-- Los identificadores y fechas se guardan como texto para no perder
-- informacion; los campos descriptivos usan NVARCHAR porque los CSV
-- estan en UTF-8 (acentos y emojis en resenas/ciudades).
-- Las columnas de auditoria (archivo_origen, fecha_ingesta) NO vienen
-- en el CSV; se llenan con sus valores por defecto al cargar.
-- =====================================================================

IF OBJECT_ID('bronze.olist_customers', 'U') IS NOT NULL DROP TABLE bronze.olist_customers;
CREATE TABLE bronze.olist_customers (
    customer_id              VARCHAR(100)  NULL,
    customer_unique_id       VARCHAR(100)  NULL,
    customer_zip_code_prefix VARCHAR(20)   NULL,
    customer_city            NVARCHAR(100) NULL,
    customer_state           VARCHAR(20)   NULL,
    archivo_origen           VARCHAR(128)  NOT NULL DEFAULT 'olist_customers_dataset.csv',
    fecha_ingesta            DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID('bronze.olist_geolocation', 'U') IS NOT NULL DROP TABLE bronze.olist_geolocation;
CREATE TABLE bronze.olist_geolocation (
    geolocation_zip_code_prefix VARCHAR(20)   NULL,
    geolocation_lat             VARCHAR(50)   NULL,
    geolocation_lng             VARCHAR(50)   NULL,
    geolocation_city            NVARCHAR(100) NULL,
    geolocation_state           VARCHAR(20)   NULL,
    archivo_origen              VARCHAR(128)  NOT NULL DEFAULT 'olist_geolocation_dataset.csv',
    fecha_ingesta               DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID('bronze.olist_orders', 'U') IS NOT NULL DROP TABLE bronze.olist_orders;
CREATE TABLE bronze.olist_orders (
    order_id                      VARCHAR(100) NULL,
    customer_id                   VARCHAR(100) NULL,
    order_status                  VARCHAR(30)  NULL,
    order_purchase_timestamp      VARCHAR(40)  NULL,
    order_approved_at             VARCHAR(40)  NULL,
    order_delivered_carrier_date  VARCHAR(40)  NULL,
    order_delivered_customer_date VARCHAR(40)  NULL,
    order_estimated_delivery_date VARCHAR(40)  NULL,
    archivo_origen                VARCHAR(128) NOT NULL DEFAULT 'olist_orders_dataset.csv',
    fecha_ingesta                 DATETIME2    NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID('bronze.olist_order_items', 'U') IS NOT NULL DROP TABLE bronze.olist_order_items;
CREATE TABLE bronze.olist_order_items (
    order_id            VARCHAR(100) NULL,
    order_item_id       VARCHAR(20)  NULL,
    product_id          VARCHAR(100) NULL,
    seller_id           VARCHAR(100) NULL,
    shipping_limit_date VARCHAR(40)  NULL,
    price               VARCHAR(30)  NULL,
    freight_value       VARCHAR(30)  NULL,
    archivo_origen      VARCHAR(128) NOT NULL DEFAULT 'olist_order_items_dataset.csv',
    fecha_ingesta       DATETIME2    NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID('bronze.olist_order_payments', 'U') IS NOT NULL DROP TABLE bronze.olist_order_payments;
CREATE TABLE bronze.olist_order_payments (
    order_id             VARCHAR(100) NULL,
    payment_sequential   VARCHAR(20)  NULL,
    payment_type         VARCHAR(40)  NULL,
    payment_installments VARCHAR(20)  NULL,
    payment_value        VARCHAR(30)  NULL,
    archivo_origen       VARCHAR(128) NOT NULL DEFAULT 'olist_order_payments_dataset.csv',
    fecha_ingesta        DATETIME2    NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID('bronze.olist_order_reviews', 'U') IS NOT NULL DROP TABLE bronze.olist_order_reviews;
CREATE TABLE bronze.olist_order_reviews (
    review_id               VARCHAR(100)  NULL,
    order_id                VARCHAR(100)  NULL,
    review_score            VARCHAR(20)   NULL,
    review_comment_title    NVARCHAR(255) NULL,
    review_comment_message  NVARCHAR(MAX) NULL,
    review_creation_date    VARCHAR(40)   NULL,
    review_answer_timestamp VARCHAR(40)   NULL,
    archivo_origen          VARCHAR(128)  NOT NULL DEFAULT 'olist_order_reviews_dataset.csv',
    fecha_ingesta           DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID('bronze.olist_products', 'U') IS NOT NULL DROP TABLE bronze.olist_products;
CREATE TABLE bronze.olist_products (
    product_id                 VARCHAR(100)  NULL,
    product_category_name      NVARCHAR(120) NULL,
    product_name_lenght        VARCHAR(20)   NULL,
    product_description_lenght VARCHAR(20)   NULL,
    product_photos_qty         VARCHAR(20)   NULL,
    product_weight_g           VARCHAR(30)   NULL,
    product_length_cm          VARCHAR(30)   NULL,
    product_height_cm          VARCHAR(30)   NULL,
    product_width_cm           VARCHAR(30)   NULL,
    archivo_origen             VARCHAR(128)  NOT NULL DEFAULT 'olist_products_dataset.csv',
    fecha_ingesta              DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID('bronze.olist_sellers', 'U') IS NOT NULL DROP TABLE bronze.olist_sellers;
CREATE TABLE bronze.olist_sellers (
    seller_id              VARCHAR(100)  NULL,
    seller_zip_code_prefix VARCHAR(20)   NULL,
    seller_city            NVARCHAR(100) NULL,
    seller_state           VARCHAR(20)   NULL,
    archivo_origen         VARCHAR(128)  NOT NULL DEFAULT 'olist_sellers_dataset.csv',
    fecha_ingesta          DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID('bronze.product_category_name_translation', 'U') IS NOT NULL DROP TABLE bronze.product_category_name_translation;
CREATE TABLE bronze.product_category_name_translation (
    product_category_name         NVARCHAR(120) NULL,
    product_category_name_english NVARCHAR(120) NULL,
    archivo_origen                VARCHAR(128)  NOT NULL DEFAULT 'product_category_name_translation.csv',
    fecha_ingesta                 DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

-- =====================================================================
-- Vistas de carga: exponen SOLO las columnas que trae cada CSV (sin las
-- de auditoria). BULK INSERT no admite lista de columnas, pero si puede
-- cargar en una vista; las columnas omitidas (archivo_origen y
-- fecha_ingesta) toman su valor DEFAULT.
-- =====================================================================
CREATE OR ALTER VIEW bronze.vw_olist_customers AS
SELECT customer_id, customer_unique_id, customer_zip_code_prefix, customer_city, customer_state
FROM bronze.olist_customers;
GO
CREATE OR ALTER VIEW bronze.vw_olist_geolocation AS
SELECT geolocation_zip_code_prefix, geolocation_lat, geolocation_lng, geolocation_city, geolocation_state
FROM bronze.olist_geolocation;
GO
CREATE OR ALTER VIEW bronze.vw_olist_orders AS
SELECT order_id, customer_id, order_status, order_purchase_timestamp, order_approved_at,
       order_delivered_carrier_date, order_delivered_customer_date, order_estimated_delivery_date
FROM bronze.olist_orders;
GO
CREATE OR ALTER VIEW bronze.vw_olist_order_items AS
SELECT order_id, order_item_id, product_id, seller_id, shipping_limit_date, price, freight_value
FROM bronze.olist_order_items;
GO
CREATE OR ALTER VIEW bronze.vw_olist_order_payments AS
SELECT order_id, payment_sequential, payment_type, payment_installments, payment_value
FROM bronze.olist_order_payments;
GO
CREATE OR ALTER VIEW bronze.vw_olist_order_reviews AS
SELECT review_id, order_id, review_score, review_comment_title, review_comment_message,
       review_creation_date, review_answer_timestamp
FROM bronze.olist_order_reviews;
GO
CREATE OR ALTER VIEW bronze.vw_olist_products AS
SELECT product_id, product_category_name, product_name_lenght, product_description_lenght,
       product_photos_qty, product_weight_g, product_length_cm, product_height_cm, product_width_cm
FROM bronze.olist_products;
GO
CREATE OR ALTER VIEW bronze.vw_olist_sellers AS
SELECT seller_id, seller_zip_code_prefix, seller_city, seller_state
FROM bronze.olist_sellers;
GO
CREATE OR ALTER VIEW bronze.vw_product_category_name_translation AS
SELECT product_category_name, product_category_name_english
FROM bronze.product_category_name_translation;
GO
