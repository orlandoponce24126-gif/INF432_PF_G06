import time
from pathlib import Path
import pandas as pd
import pyodbc

SERVER = "localhost"
DATABASE = "Olist_DW"
RAW_DIR = Path(r"C:\sql\olist_dwh\data\raw")

# Mapeo: (archivo_csv, tabla_bronze)
TABLAS = [
    ("olist_customers_dataset.csv", "bronze.olist_customers"),
    ("olist_geolocation_dataset.csv", "bronze.olist_geolocation"),
    ("olist_orders_dataset.csv", "bronze.olist_orders"),
    ("olist_order_items_dataset.csv", "bronze.olist_order_items"),
    ("olist_order_payments_dataset.csv", "bronze.olist_order_payments"),
    ("olist_order_reviews_dataset.csv", "bronze.olist_order_reviews"),
    ("olist_products_dataset.csv", "bronze.olist_products"),
    ("olist_sellers_dataset.csv", "bronze.olist_sellers"),
    ("product_category_name_translation.csv", "bronze.product_category_name_translation"),
]


def get_conn():
    conn_str = (
        f"DRIVER={{ODBC Driver 17 for SQL Server}};"
        f"SERVER={SERVER};"
        f"DATABASE={DATABASE};"
        f"Trusted_Connection=yes;"
    )
    return pyodbc.connect(conn_str, fast_executemany=True)


def main():
    conn = get_conn()
    cursor = conn.cursor()

    for csv_name, tabla in TABLAS:
        inicio = time.perf_counter()
        csv_path = RAW_DIR / csv_name
        try:
            df = pd.read_csv(csv_path, dtype=str, keep_default_na=False)
            filas_origen = len(df)

            # Obtener columnas de la tabla (excluyendo columnas con DEFAULT de auditoría)
            schema_name, table_name = tabla.split(".")
            cursor.execute(
                """
                SELECT COLUMN_NAME
                FROM INFORMATION_SCHEMA.COLUMNS
                WHERE TABLE_SCHEMA = ? AND TABLE_NAME = ?
                  AND COLUMN_NAME NOT IN ('archivo_origen', 'fecha_ingesta')
                ORDER BY ORDINAL_POSITION
                """,
                schema_name,
                table_name,
            )
            cols_destino = [r[0] for r in cursor.fetchall()]

            # Alinear columnas disponibles
            cols_presentes = [c for c in cols_destino if c in df.columns]
            df = df[cols_presentes]

            # Convertir vacíos a None para SQL NULL
            df = df.replace({"": None})
            filas = [tuple(x) for x in df.itertuples(index=False, name=None)]

            cursor.execute(f"TRUNCATE TABLE {tabla}")
            placeholders = ", ".join(["?"] * len(cols_presentes))
            col_list = ", ".join(cols_presentes)
            sql_insert = f"INSERT INTO {tabla} ({col_list}) VALUES ({placeholders})"

            if filas:
                cursor.executemany(sql_insert, filas)

            duracion_ms = int((time.perf_counter() - inicio) * 1000)
            cursor.execute(
                """
                INSERT INTO etl.dwh_load_log
                    (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado)
                VALUES ('BRONZE', ?, ?, ?, ?, 'OK')
                """,
                tabla,
                filas_origen,
                len(filas),
                duracion_ms,
            )
            conn.commit()
            print(f"[OK] {tabla}: {len(filas)} filas en {duracion_ms} ms")

        except Exception as ex:
            conn.rollback()
            duracion_ms = int((time.perf_counter() - inicio) * 1000)
            cursor.execute(
                """
                INSERT INTO etl.dwh_load_log
                    (capa, tabla_destino, filas_origen, filas_cargadas, duracion_ms, estado, mensaje_error)
                VALUES ('BRONZE', ?, NULL, 0, ?, 'ERROR', ?)
                """,
                tabla,
                duracion_ms,
                str(ex),
            )
            conn.commit()
            print(f"[ERROR] {tabla}: {ex}")

    cursor.close()
    conn.close()


if __name__ == "__main__":
    main()