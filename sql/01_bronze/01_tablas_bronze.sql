USE Olist_DW;
GO

IF OBJECT_ID('bronze.olist_customers', 'U') IS NOT NULL DROP TABLE bronze.olist_customers;
CREATE TABLE bronze.olist_customers (
    customer_id              VARCHAR(100) NULL,
    customer_unique_id       VARCHAR(100) NULL,
    customer_zip_code_prefix VARCHAR(20)  NULL,
    customer_city            VARCHAR(100) NULL,
    customer_state           VARCHAR(20)  NULL,
    archivo_origen           VARCHAR(128) NOT NULL DEFAULT 'olist_customers_dataset.csv',
    fecha_ingesta            DATETIME2    NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID('bronze.olist_geolocation', 'U') IS NOT NULL DROP TABLE bronze.olist_geolocation;
CREATE TABLE bronze.olist_geolocation (
    geolocation_zip_code_prefix VARCHAR(20)  NULL,
    geolocation_lat             VARCHAR(50)  NULL,
    geolocation_lng             VARCHAR(50)  NULL,
    geolocation_city            VARCHAR(100) NULL,
    geolocation_state           VARCHAR(20)  NULL,
    archivo_origen              VARCHAR(128) NOT NULL DEFAULT 'olist_geolocation_dataset.csv',
    fecha_ingesta               DATETIME2    NOT NULL DEFAULT SYSDATETIME()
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
    review_id               VARCHAR(100) NULL,
    order_id                VARCHAR(100) NULL,
    review_score            VARCHAR(20)  NULL,
    review_comment_title    VARCHAR(255) NULL,
    review_comment_message  VARCHAR(MAX) NULL,
    review_creation_date    VARCHAR(40)  NULL,
    review_answer_timestamp VARCHAR(40)  NULL,
    archivo_origen          VARCHAR(128) NOT NULL DEFAULT 'olist_order_reviews_dataset.csv',
    fecha_ingesta           DATETIME2    NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID('bronze.olist_products', 'U') IS NOT NULL DROP TABLE bronze.olist_products;
CREATE TABLE bronze.olist_products (
    product_id                 VARCHAR(100) NULL,
    product_category_name      VARCHAR(120) NULL,
    product_name_lenght        VARCHAR(20)  NULL,
    product_description_lenght VARCHAR(20)  NULL,
    product_photos_qty         VARCHAR(20)  NULL,
    product_weight_g           VARCHAR(30)  NULL,
    product_length_cm          VARCHAR(30)  NULL,
    product_height_cm          VARCHAR(30)  NULL,
    product_width_cm           VARCHAR(30)  NULL,
    archivo_origen             VARCHAR(128) NOT NULL DEFAULT 'olist_products_dataset.csv',
    fecha_ingesta              DATETIME2    NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID('bronze.olist_sellers', 'U') IS NOT NULL DROP TABLE bronze.olist_sellers;
CREATE TABLE bronze.olist_sellers (
    seller_id              VARCHAR(100) NULL,
    seller_zip_code_prefix VARCHAR(20)  NULL,
    seller_city            VARCHAR(100) NULL,
    seller_state           VARCHAR(20)  NULL,
    archivo_origen         VARCHAR(128) NOT NULL DEFAULT 'olist_sellers_dataset.csv',
    fecha_ingesta          DATETIME2    NOT NULL DEFAULT SYSDATETIME()
);
GO

IF OBJECT_ID('bronze.product_category_name_translation', 'U') IS NOT NULL DROP TABLE bronze.product_category_name_translation;
CREATE TABLE bronze.product_category_name_translation (
    product_category_name         VARCHAR(120) NULL,
    product_category_name_english VARCHAR(120) NULL,
    archivo_origen                VARCHAR(128) NOT NULL DEFAULT 'product_category_name_translation.csv',
    fecha_ingesta                 DATETIME2    NOT NULL DEFAULT SYSDATETIME()
);
GO