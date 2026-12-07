"""Utilidades de conexion y E/S para los notebooks de mineria (INF432_PF_G06).

Reglas del proyecto:
  * Los notebooks leen SOLO de la capa gold de Olist_DW.
  * Los resultados (pronosticos, segmentos, clases, metricas) se escriben de
    vuelta en tablas gold.* (borrar + insertar => re-ejecutable).
  * Rutas relativas a la carpeta mineria/ y semillas fijas (R9).

Servidor: se toma de la variable de entorno OLIST_SQL_SERVER; si no existe se
prueban 'localhost' y 'localhost\\SQLEXPRESS' (instancia por defecto de SQL
Server Express). No se guardan credenciales: se usa autenticacion de Windows.
"""
from __future__ import annotations

import contextlib
import math
import os
from pathlib import Path

import numpy as np
import pandas as pd
import pyodbc

DATABASE = os.environ.get("OLIST_SQL_DB", "Olist_DW")
SERVERS = (
    [os.environ["OLIST_SQL_SERVER"]]
    if os.environ.get("OLIST_SQL_SERVER")
    else ["localhost", r"localhost\SQLEXPRESS"]
)
DRIVERS = [
    "ODBC Driver 18 for SQL Server",
    "ODBC Driver 17 for SQL Server",
    "SQL Server",
]

# Carpeta de figuras (relativa a mineria/), usada por el informe y las diapositivas
FIG_DIR = Path(__file__).resolve().parent / "figuras"
FIG_DIR.mkdir(exist_ok=True)

SEED = 42

# Ventana de la serie de pronostico (D1).
#  * Inicio 2017-01-02: en sep-dic 2016 la plataforma recien arranca (pocas
#    decenas de pedidos y semanas sin ventas), no representa la operacion.
#  * Fin: ultima semana COMPLETA antes del corte del dataset (las ultimas
#    semanas de ago/sep 2018 estan truncadas y no son caidas reales de venta).
SERIE_INICIO = "2017-01-02"

_conn_str: str | None = None


def get_conn() -> pyodbc.Connection:
    global _conn_str
    if _conn_str:
        return pyodbc.connect(_conn_str, timeout=30)
    available = set(pyodbc.drivers())
    last: Exception | None = None
    for srv in SERVERS:
        for drv in DRIVERS:
            if drv not in available:
                continue
            cs = (
                f"DRIVER={{{drv}}};SERVER={srv};DATABASE={DATABASE};"
                "Trusted_Connection=yes;TrustServerCertificate=yes;Encrypt=no;"
            )
            try:
                conn = pyodbc.connect(cs, timeout=10)
                _conn_str = cs
                return conn
            except pyodbc.Error as exc:  # pragma: no cover
                last = exc
    raise RuntimeError(
        f"No se pudo conectar a {DATABASE} en {SERVERS}. "
        "Defina OLIST_SQL_SERVER con el nombre de su instancia."
    ) from last


def read_sql(query: str, params=None) -> pd.DataFrame:
    with contextlib.closing(get_conn()) as conn:
        cur = conn.cursor()
        cur.execute(query, params or [])
        cols = [d[0] for d in cur.description]
        df = pd.DataFrame.from_records(cur.fetchall(), columns=cols)
    # DECIMAL de SQL Server llega como decimal.Decimal: convertir a float
    for c in df.columns:
        if df[c].dtype == object and len(df) and df[c].map(lambda v: hasattr(v, "as_tuple")).any():
            df[c] = pd.to_numeric(df[c], errors="coerce")
    return df


def execute(query: str, params=None) -> None:
    with contextlib.closing(get_conn()) as conn:
        cur = conn.cursor()
        cur.execute(query, params or [])
        conn.commit()


def delete(table: str, where: str = "1=1", params=None) -> None:
    execute(f"DELETE FROM {table} WHERE {where}", params or [])


def _clean(value):
    if value is None:
        return None
    if isinstance(value, np.generic):
        value = value.item()
    if isinstance(value, float) and math.isnan(value):
        return None
    if hasattr(value, "to_pydatetime"):
        return value.to_pydatetime()
    return value


def insert_df(table: str, columns, rows, batch: int = 2000) -> int:
    rows = list(rows)
    if not rows:
        return 0
    cols = ", ".join(columns)
    marks = ", ".join("?" for _ in columns)
    sql = f"INSERT INTO {table} ({cols}) VALUES ({marks})"
    total = 0
    with contextlib.closing(get_conn()) as conn:
        cur = conn.cursor()
        cur.fast_executemany = True
        for i in range(0, len(rows), batch):
            chunk = [tuple(_clean(v) for v in row) for row in rows[i : i + batch]]
            cur.executemany(sql, chunk)
            conn.commit()
            total += len(chunk)
    return total


def serie_semanal() -> pd.DataFrame:
    """Venta semanal (lunes a domingo) desde gold.fact_pedidos + gold.dim_tiempo.

    Devuelve columnas ds (lunes de la semana), y (venta BRL), feriados (n.o de
    feriados nacionales en la semana, desde dim_tiempo.es_feriado) y
    black_friday (1 si la semana contiene el viernes negro).
    """
    diario = read_sql(
        """
        SELECT t.fecha, t.es_feriado, ISNULL(v.venta, 0) AS venta
        FROM gold.dim_tiempo t
        LEFT JOIN (
            SELECT fecha_pedido_key, SUM(valor_total) AS venta
            FROM gold.fact_pedidos
            WHERE fecha_pedido_key <> 0
            GROUP BY fecha_pedido_key
        ) v ON v.fecha_pedido_key = t.fecha_key
        WHERE t.fecha_key <> 0
        ORDER BY t.fecha
        """
    )
    diario["fecha"] = pd.to_datetime(diario["fecha"])
    diario["venta"] = diario["venta"].astype(float)
    diario["es_feriado"] = diario["es_feriado"].astype(int)
    # Ultimo dia con operacion "normal": venta diaria >= 10 % de la mediana de
    # los dias con venta (las colas del dataset traen pedidos sueltos).
    con_venta = diario[diario["venta"] > 0]
    umbral = 0.10 * con_venta["venta"].median()
    ultima_venta = con_venta.loc[con_venta["venta"] >= umbral, "fecha"].max()
    # Se cierra en el domingo anterior que complete la semana lunes-domingo
    fin = ultima_venta - pd.Timedelta(days=(ultima_venta.dayofweek + 1) % 7)
    d = diario[(diario["fecha"] >= SERIE_INICIO) & (diario["fecha"] <= fin)].copy()
    d["ds"] = d["fecha"] - pd.to_timedelta(d["fecha"].dt.dayofweek, unit="D")
    sem = d.groupby("ds").agg(y=("venta", "sum"), feriados=("es_feriado", "sum")).reset_index()
    sem["black_friday"] = sem["ds"].map(lambda s: int(_es_semana_black_friday(s)))
    return sem


def _es_semana_black_friday(lunes: pd.Timestamp) -> bool:
    # Viernes negro = viernes siguiente al 4.o jueves de noviembre
    for anio in (lunes.year, lunes.year + 1):
        nov = pd.Timestamp(anio, 11, 1)
        primer_jueves = nov + pd.Timedelta(days=(3 - nov.dayofweek) % 7)
        bf = primer_jueves + pd.Timedelta(weeks=3, days=1)
        if lunes <= bf <= lunes + pd.Timedelta(days=6):
            return True
    return False


def black_friday_dates(anios) -> pd.DataFrame:
    filas = []
    for anio in anios:
        nov = pd.Timestamp(anio, 11, 1)
        primer_jueves = nov + pd.Timedelta(days=(3 - nov.dayofweek) % 7)
        bf = primer_jueves + pd.Timedelta(weeks=3, days=1)
        filas.append(bf - pd.Timedelta(days=bf.dayofweek))  # lunes de esa semana
    return pd.DataFrame({"ds": filas})


def metricas_error(y_true, y_pred) -> dict:
    y_true = np.asarray(y_true, dtype=float)
    y_pred = np.asarray(y_pred, dtype=float)
    err = y_true - y_pred
    mask = y_true != 0
    return {
        "rmse": float(np.sqrt(np.mean(err**2))),
        "mae": float(np.mean(np.abs(err))),
        "mape": float(np.mean(np.abs(err[mask] / y_true[mask])) * 100),
    }


def preparar_prophet() -> None:
    """Ajustes para que Prophet (wheel de Windows) funcione con cmdstanpy 1.3+.

    El wheel incluye CmdStan sin `makefile` (cmdstanpy >= 1.3 lo valida) y
    cmdstanpy busca tbb.dll en el PATH.
    """
    try:
        import prophet
    except ImportError:
        return
    stan_dir = Path(prophet.__file__).parent / "stan_model"
    for base in stan_dir.glob("cmdstan-*"):
        makefile = base / "makefile"
        if not makefile.exists():
            with contextlib.suppress(OSError):
                makefile.write_text(f"CMDSTAN_VERSION = {base.name.split('-')[-1]}\n", encoding="ascii")
        tbb = base / "stan" / "lib" / "stan_math" / "lib" / "tbb"
        if tbb.exists():
            os.environ["PATH"] = str(tbb) + os.pathsep + os.environ.get("PATH", "")
