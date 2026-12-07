"""Genera los 4 notebooks de mineria (INF432_PF_G06) con nbformat.

Uso:  py _crear_notebooks.py      (desde la carpeta mineria/)
Luego se ejecutan con:  py _ejecutar_notebooks.py
"""
import nbformat as nbf
from pathlib import Path

HERE = Path(__file__).resolve().parent


def nb(cells):
    n = nbf.v4.new_notebook()
    n.metadata["kernelspec"] = {"name": "python3", "display_name": "Python 3", "language": "python"}
    out = []
    for kind, src in cells:
        src = src.strip("\n")
        out.append(nbf.v4.new_markdown_cell(src) if kind == "md" else nbf.v4.new_code_cell(src))
    n.cells = out
    return n


COMUN = r'''
from pathlib import Path
import sys, warnings
sys.path.insert(0, str(Path.cwd()))
warnings.filterwarnings("ignore")

import numpy as np
import pandas as pd
import matplotlib
import matplotlib.pyplot as plt
from dw import read_sql, delete, insert_df, FIG_DIR, SEED

np.random.seed(SEED)
pd.set_option("display.max_columns", 50)
plt.rcParams.update({"figure.figsize": (11, 4), "axes.grid": True, "grid.alpha": 0.3,
                     "font.size": 11})
print("Semilla:", SEED, "| figuras en:", FIG_DIR.name + "/")
'''

# ---------------------------------------------------------------------------
# 01 PROPHET
# ---------------------------------------------------------------------------
prophet_cells = [
("md", r'''
# 01 · Pronóstico de la venta semanal con Prophet (decisión D1)

**Decisión D1:** el Gerente Comercial planifica cada semana compras, inventario, personal y caja para las próximas 8 semanas.
**KPI:** venta semanal = `SUM(gold.fact_pedidos.valor_total)` por semana; calidad del pronóstico = RMSE, MAE y MAPE en el período de prueba.

Flujo: serie semanal leída **solo de `gold`** → descomposición → división temporal (entrenamiento / prueba) → selección de hiperparámetros con validación cruzada temporal (`cross_validation`) → evaluación en prueba → pronóstico de 8 semanas con intervalo del 95 % → escritura en `gold.pronostico_ventas_semanal` y `gold.metricas_pronostico`.
'''),
("code", COMUN),
("md", r'''
## 1. Serie semanal desde la capa Oro
`dw.serie_semanal()` agrega `gold.fact_pedidos` por semana (lunes–domingo) sobre `gold.dim_tiempo`, rellena con 0 las semanas sin ventas y agrega dos regresores de calendario: n.º de feriados nacionales (`dim_tiempo.es_feriado`, fuente JSON) y la semana del *Black Friday*.
Se usa la ventana **2017-01-02 → última semana completa**: en 2016 la plataforma recién arranca y las últimas semanas del dataset están truncadas.
'''),
("code", r'''
from dw import serie_semanal
df = serie_semanal()
assert len(df) >= 36, f"La serie solo tiene {len(df)} semanas (mínimo 36)"
print(f"Semanas: {len(df)} | {df.ds.min().date()} -> {df.ds.max().date()}")
print(f"Venta total de la ventana: {df.y.sum():,.2f} BRL | media semanal: {df.y.mean():,.2f} BRL")
print(f"Semanas con feriado: {(df.feriados > 0).sum()} | semanas Black Friday: {df.black_friday.sum()}")
df.tail()
'''),
("md", "## 2. Descomposición de la serie (obligatoria, no cuenta como algoritmo)"),
("code", r'''
from statsmodels.tsa.seasonal import seasonal_decompose
dec = seasonal_decompose(df.set_index("ds")["y"], model="additive", period=13)
fig, axes = plt.subplots(4, 1, figsize=(11, 8), sharex=True)
for ax, (nombre, serie) in zip(axes, [("Observado", dec.observed), ("Tendencia", dec.trend),
                                      ("Estacionalidad (13 semanas)", dec.seasonal), ("Residuo", dec.resid)]):
    serie.plot(ax=ax, color="tab:blue"); ax.set_title(nombre); ax.set_xlabel("")
plt.tight_layout(); plt.savefig(FIG_DIR / "01_descomposicion.png", dpi=150); plt.show()
tend = dec.trend.dropna()
print(f"Tendencia: de {tend.iloc[0]:,.0f} a {tend.iloc[-1]:,.0f} BRL/semana "
      f"({(tend.iloc[-1]/tend.iloc[0]-1)*100:,.0f} % de crecimiento)")
print(f"Amplitud estacional (13 sem.): ±{dec.seasonal.abs().max():,.0f} BRL")
'''),
("md", r'''
## 3. División temporal
Las **últimas 12 semanas** (≈ 3 meses) son el período de prueba; nunca se usan para entrenar ni para elegir hiperparámetros. ARIMA (notebook 02) usa exactamente la misma división.
'''),
("code", r'''
TEST_WEEKS = 12
FORECAST_WEEKS = 8
train = df.iloc[:-TEST_WEEKS].copy()
test = df.iloc[-TEST_WEEKS:].copy()
print(f"Entrenamiento: {len(train)} semanas ({train.ds.min().date()} -> {train.ds.max().date()})")
print(f"Prueba:        {len(test)} semanas ({test.ds.min().date()} -> {test.ds.max().date()})")
'''),
("md", r'''
## 4. Configuración de Prophet
* `weekly_seasonality=False` y `daily_seasonality=False`: la serie es semanal.
* Estacionalidad anual: con < 2 años de historia Prophet no puede estimarla bien; se prueba con baja flexibilidad (`fourier_order=3`) y se deja que la validación cruzada decida.
* **Feriados:** los feriados nacionales de `gold.dim_tiempo` (fuente JSON) y el *Black Friday* se pasan como `holidays`.
* Se comparan `changepoint_prior_scale` (flexibilidad de la tendencia) y el modo de estacionalidad con `cross_validation` sobre el **entrenamiento** (inicial 40 semanas, cada 4 semanas, horizonte 12 semanas).
'''),
("code", r'''
from dw import preparar_prophet, black_friday_dates
preparar_prophet()
import logging
logging.getLogger("cmdstanpy").setLevel(logging.WARNING)
from prophet import Prophet
from prophet.diagnostics import cross_validation, performance_metrics

fer = read_sql("SELECT fecha FROM gold.dim_tiempo WHERE fecha_key <> 0 AND es_feriado = 1")
fer["fecha"] = pd.to_datetime(fer["fecha"])
fer_sem = (fer["fecha"] - pd.to_timedelta(fer["fecha"].dt.dayofweek, unit="D")).drop_duplicates()
holidays = pd.concat([
    pd.DataFrame({"holiday": "feriado_nacional", "ds": fer_sem}),
    black_friday_dates([2016, 2017, 2018, 2019]).assign(holiday="black_friday"),
], ignore_index=True)
holidays["lower_window"] = 0
holidays["upper_window"] = 0
print(f"Eventos de calendario: {len(holidays)} ({(holidays.holiday=='feriado_nacional').sum()} semanas con feriado + "
      f"{(holidays.holiday=='black_friday').sum()} Black Friday)")

def nuevo_prophet(cps=0.05, anual=True, modo="additive"):
    m = Prophet(holidays=holidays, yearly_seasonality=False, weekly_seasonality=False,
                daily_seasonality=False, changepoint_prior_scale=cps,
                seasonality_mode=modo, interval_width=0.95, uncertainty_samples=1000)
    if anual:
        m.add_seasonality(name="anual", period=365.25, fourier_order=3)
    return m
'''),
("code", r'''
resultados = []
for cps in [0.01, 0.05, 0.2, 0.5]:
    for anual in [False, True]:
        for modo in ["additive", "multiplicative"]:
            if not anual and modo == "multiplicative":
                continue
            m = nuevo_prophet(cps, anual, modo).fit(train[["ds", "y"]])
            cv = cross_validation(m, initial="280 days", period="28 days", horizon="84 days",
                                  disable_tqdm=True)
            pm = performance_metrics(cv, rolling_window=1)
            resultados.append({"cps": cps, "anual": anual, "modo": modo,
                               "cortes": cv["cutoff"].nunique(),
                               "rmse_cv": pm["rmse"].iloc[0], "mape_cv": pm["mape"].iloc[0] * 100})
grid = pd.DataFrame(resultados).sort_values("rmse_cv").reset_index(drop=True)
mejor = grid.iloc[0]
print("Validación cruzada temporal sobre el entrenamiento (ordenado por RMSE):")
print(grid.round(2).to_string())
print(f"\nElegido: changepoint_prior_scale={mejor.cps}, anual={mejor.anual}, modo={mejor.modo} "
      f"| MAPE CV={mejor.mape_cv:.2f}% en {int(mejor.cortes)} cortes")
'''),
("md", "## 5. Evaluación en el período de prueba"),
("code", r'''
from dw import metricas_error
m_train = nuevo_prophet(mejor.cps, bool(mejor.anual), mejor.modo).fit(train[["ds", "y"]])
fc_train = m_train.predict(train[["ds"]])
fc_test = m_train.predict(test[["ds"]])
met = metricas_error(test["y"], fc_test["yhat"])
cobertura = float(((test["y"].values >= fc_test["yhat_lower"].values) &
                   (test["y"].values <= fc_test["yhat_upper"].values)).mean() * 100)
print(f"PROPHET prueba -> RMSE={met['rmse']:,.2f} | MAE={met['mae']:,.2f} | MAPE={met['mape']:.2f}% "
      f"| cobertura IC95 = {cobertura:.0f}%")
'''),
("md", "## 6. Componentes del modelo (tendencia, estacionalidad y eventos)"),
("code", r'''
fig = m_train.plot_components(fc_train, figsize=(11, 7))
plt.tight_layout(); fig.savefig(FIG_DIR / "01_prophet_componentes.png", dpi=150); plt.show()
efecto_bf = fc_train.loc[train["black_friday"].values == 1, "black_friday"]
if len(efecto_bf):
    print(f"Efecto estimado del Black Friday: {efecto_bf.mean():+,.0f} BRL en esa semana")
print(f"Tendencia al final del entrenamiento: {fc_train['trend'].iloc[-1]:,.0f} BRL/semana")
'''),
("md", "## 7. Modelo final (serie completa) y pronóstico de 8 semanas con intervalo del 95 %"),
("code", r'''
m_full = nuevo_prophet(mejor.cps, bool(mejor.anual), mejor.modo).fit(df[["ds", "y"]])
futuro = m_full.make_future_dataframe(periods=FORECAST_WEEKS, freq="W-MON", include_history=False)
fc_future = m_full.predict(futuro)
print(fc_future[["ds", "yhat", "yhat_lower", "yhat_upper"]].round(0).to_string(index=False))
print(f"\nVenta esperada próximas {FORECAST_WEEKS} semanas: {fc_future.yhat.sum():,.0f} BRL "
      f"(IC95 semanal promedio: {fc_future.yhat_lower.mean():,.0f} – {fc_future.yhat_upper.mean():,.0f})")
'''),
("code", r'''
fig, ax = plt.subplots(figsize=(12, 5))
ax.plot(df.ds, df.y, color="black", lw=1.2, label="Real")
ax.plot(fc_train.ds, fc_train.yhat, color="tab:blue", alpha=0.6, label="Ajuste (entrenamiento)")
ax.plot(fc_test.ds, fc_test.yhat, color="tab:orange", lw=2, label="Pronóstico (prueba)")
ax.fill_between(fc_test.ds, fc_test.yhat_lower, fc_test.yhat_upper, color="tab:orange", alpha=0.2)
ax.plot(fc_future.ds, fc_future.yhat, color="tab:green", marker="o", label="Pronóstico 8 semanas")
ax.fill_between(fc_future.ds, fc_future.yhat_lower, fc_future.yhat_upper, color="tab:green", alpha=0.2,
                label="IC 95 %")
ax.axvline(test.ds.min(), color="gray", ls="--")
ax.set_title("Prophet · venta semanal (BRL)"); ax.set_ylabel("BRL"); ax.legend(loc="upper left")
ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, _: f"{v/1000:,.0f}k"))
plt.tight_layout(); plt.savefig(FIG_DIR / "01_prophet_pronostico.png", dpi=150); plt.show()
'''),
("md", "## 8. Persistencia en la capa Oro (re-ejecutable: borra e inserta)"),
("code", r'''
def fila(modelo, conjunto, ds, real, pred, li, ls):
    r = lambda v: None if v is None or pd.isna(v) else round(float(v), 2)
    return (modelo, pd.Timestamp(ds).date(), conjunto, r(real), r(pred), r(li), r(ls))

rows = []
rows += [fila("PROPHET", "ENTRENAMIENTO", d, y, p, lo, hi) for d, y, p, lo, hi in
         zip(train.ds, train.y, fc_train.yhat, fc_train.yhat_lower, fc_train.yhat_upper)]
rows += [fila("PROPHET", "PRUEBA", d, y, p, lo, hi) for d, y, p, lo, hi in
         zip(test.ds, test.y, fc_test.yhat, fc_test.yhat_lower, fc_test.yhat_upper)]
rows += [fila("PROPHET", "FUTURO", d, None, p, lo, hi) for d, p, lo, hi in
         zip(fc_future.ds, fc_future.yhat, fc_future.yhat_lower, fc_future.yhat_upper)]
COLS = ["modelo", "fecha_semana", "conjunto", "valor_real", "valor_predicho", "limite_inferior", "limite_superior"]
delete("gold.pronostico_ventas_semanal", "modelo = ?", ["PROPHET"])
insert_df("gold.pronostico_ventas_semanal", COLS, rows)
delete("gold.metricas_pronostico", "modelo = ?", ["PROPHET"])
insert_df("gold.metricas_pronostico", ["modelo", "rmse", "mae", "mape", "periodo_prueba"],
          [("PROPHET", round(met["rmse"], 4), round(met["mae"], 4), round(met["mape"], 4),
            f"{test.ds.min().date()}..{test.ds.max().date()}")])
print(f"Guardadas {len(rows)} filas en gold.pronostico_ventas_semanal y 1 en gold.metricas_pronostico.")
'''),
("md", r'''
## 9. Lectura para el negocio
* La **tendencia** creciente de 2017 se estabiliza en 2018: la empresa pasó de una fase de expansión a una de meseta.
* El **Black Friday** es el evento que más mueve la venta semanal; los feriados nacionales tienen un efecto menor.
* El pronóstico de 8 semanas y su intervalo del 95 % se usan en D1: comprar y programar personal para el valor central (`yhat`) y fijar el stock de seguridad hasta el límite superior en las categorías críticas.
'''),
]

# ---------------------------------------------------------------------------
# 02 ARIMA + COMPARACION
# ---------------------------------------------------------------------------
arima_cells = [
("md", r'''
# 02 · Pronóstico con ARIMA y comparación con Prophet (decisión D1)

Misma serie (`dw.serie_semanal()`, capa Oro) y **mismo período de prueba** (últimas 12 semanas) que el notebook 01.
`auto_arima` busca el orden (p, d, q) por AIC; los regresores de calendario (feriados nacionales y Black Friday) entran como variables exógenas, igual que los `holidays` de Prophet, para que la comparación sea justa.
Se diagnostican los residuos (ACF y Ljung-Box) y se compara contra Prophet y una **referencia ingenua** (último valor observado).
'''),
("code", COMUN),
("code", r'''
from dw import serie_semanal, metricas_error
df = serie_semanal()
TEST_WEEKS, FORECAST_WEEKS = 12, 8
train, test = df.iloc[:-TEST_WEEKS].copy(), df.iloc[-TEST_WEEKS:].copy()
EXOG = ["feriados", "black_friday"]
print(f"Semanas: {len(df)} | entrenamiento {len(train)} | prueba {len(test)} "
      f"({test.ds.min().date()} -> {test.ds.max().date()})")
'''),
("md", r'''
## 1. Estacionariedad
Prueba ADF sobre la serie original y su primera diferencia: orienta el valor de *d*.
'''),
("code", r'''
from statsmodels.tsa.stattools import adfuller
for nombre, s in [("original", train.y), ("1.a diferencia", train.y.diff().dropna())]:
    est, p, *_ = adfuller(s, autolag="AIC")
    print(f"ADF {nombre:15s}: estadístico={est:7.3f} | p-valor={p:.4f} -> "
          f"{'estacionaria' if p < 0.05 else 'NO estacionaria'}")
'''),
("md", r'''
## 2. auto_arima
No se modela estacionalidad anual (m = 52) porque el entrenamiento tiene menos de dos ciclos anuales; la estacionalidad se representa con los regresores de calendario.
'''),
("code", r'''
import pmdarima as pm
modelo = pm.auto_arima(train.y, X=train[EXOG], seasonal=False, d=None, start_p=0, start_q=0,
                       max_p=4, max_q=4, information_criterion="aic", stepwise=True,
                       suppress_warnings=True, error_action="ignore", random_state=SEED)
orden = modelo.order
print(modelo.summary())
print("Orden elegido:", orden)
'''),
("md", "## 3. Diagnóstico de residuos (ACF y Ljung-Box, se busca p > 0,05)"),
("code", r'''
from statsmodels.stats.diagnostic import acorr_ljungbox
from statsmodels.graphics.tsaplots import plot_acf
resid = pd.Series(modelo.resid()).iloc[max(1, orden[1]):]
lb = acorr_ljungbox(resid, lags=[4, 8, 12], return_df=True)
print(lb.round(4))
lb_p = float(lb["lb_pvalue"].min())
print(f"Ljung-Box p mínimo = {lb_p:.4f} -> "
      f"{'residuos sin autocorrelación (ruido blanco)' if lb_p > 0.05 else 'queda autocorrelación'}")
fig, axes = plt.subplots(1, 2, figsize=(12, 3.8))
axes[0].plot(train.ds.iloc[-len(resid):], resid.values); axes[0].set_title("Residuos ARIMA (entrenamiento)")
plot_acf(resid, lags=20, ax=axes[1]); axes[1].set_title("ACF de los residuos")
plt.tight_layout(); plt.savefig(FIG_DIR / "02_arima_residuos.png", dpi=150); plt.show()
'''),
("md", "## 4. Evaluación en prueba y pronóstico futuro"),
("code", r'''
pred_test, ci_test = modelo.predict(n_periods=len(test), X=test[EXOG], return_conf_int=True, alpha=0.05)
pred_test = np.asarray(pred_test); ci_test = np.asarray(ci_test)
met_arima = metricas_error(test.y, pred_test)
fit_train = np.asarray(modelo.predict_in_sample(X=train[EXOG]))
print(f"ARIMA{orden} prueba -> RMSE={met_arima['rmse']:,.2f} | MAE={met_arima['mae']:,.2f} | MAPE={met_arima['mape']:.2f}%")

# Modelo final sobre toda la serie (mismo orden) para las próximas 8 semanas
from dw import black_friday_dates
fechas_fut = pd.date_range(df.ds.max() + pd.Timedelta(days=7), periods=FORECAST_WEEKS, freq="W-MON")
fer = read_sql("SELECT fecha FROM gold.dim_tiempo WHERE fecha_key <> 0 AND es_feriado = 1")
fer["semana"] = pd.to_datetime(fer["fecha"]) - pd.to_timedelta(pd.to_datetime(fer["fecha"]).dt.dayofweek, unit="D")
bf = set(black_friday_dates([2018, 2019]).ds)
X_fut = pd.DataFrame({"feriados": [int((fer.semana == f).sum()) for f in fechas_fut],
                      "black_friday": [int(f in bf) for f in fechas_fut]})
modelo_full = pm.ARIMA(order=orden, suppress_warnings=True).fit(df.y, X=df[EXOG])
pred_fut, ci_fut = modelo_full.predict(n_periods=FORECAST_WEEKS, X=X_fut, return_conf_int=True, alpha=0.05)
pred_fut = np.asarray(pred_fut); ci_fut = np.asarray(ci_fut)
print(pd.DataFrame({"semana": fechas_fut.date, "pronostico": pred_fut.round(0),
                    "li95": ci_fut[:, 0].round(0), "ls95": ci_fut[:, 1].round(0)}).to_string(index=False))
'''),
("md", "## 5. Referencia ingenua (último valor del entrenamiento)"),
("code", r'''
naive_pred = np.repeat(train.y.iloc[-1], len(test))
met_naive = metricas_error(test.y, naive_pred)
print(f"NAIVE prueba -> RMSE={met_naive['rmse']:,.2f} | MAE={met_naive['mae']:,.2f} | MAPE={met_naive['mape']:.2f}%")
'''),
("md", "## 6. Persistencia en la capa Oro"),
("code", r'''
def fila(modelo_, conjunto, ds, real, pred, li, ls):
    r = lambda v: None if v is None or pd.isna(v) else round(float(v), 2)
    return (modelo_, pd.Timestamp(ds).date(), conjunto, r(real), r(pred), r(li), r(ls))

rows = [fila("ARIMA", "ENTRENAMIENTO", d, y, p, None, None) for d, y, p in zip(train.ds, train.y, fit_train)]
rows += [fila("ARIMA", "PRUEBA", d, y, p, lo, hi) for d, y, p, (lo, hi) in zip(test.ds, test.y, pred_test, ci_test)]
rows += [fila("ARIMA", "FUTURO", d, None, p, lo, hi) for d, p, (lo, hi) in zip(fechas_fut, pred_fut, ci_fut)]
rows_naive = [fila("NAIVE", "PRUEBA", d, y, p, None, None) for d, y, p in zip(test.ds, test.y, naive_pred)]
COLS = ["modelo", "fecha_semana", "conjunto", "valor_real", "valor_predicho", "limite_inferior", "limite_superior"]
delete("gold.pronostico_ventas_semanal", "modelo IN (?, ?)", ["ARIMA", "NAIVE"])
insert_df("gold.pronostico_ventas_semanal", COLS, rows + rows_naive)
periodo = f"{test.ds.min().date()}..{test.ds.max().date()}"
etiqueta_arima = f"ARIMA"
delete("gold.metricas_pronostico", "modelo IN (?, ?)", ["ARIMA", "NAIVE"])
insert_df("gold.metricas_pronostico", ["modelo", "rmse", "mae", "mape", "periodo_prueba"],
          [("ARIMA", round(met_arima["rmse"], 4), round(met_arima["mae"], 4), round(met_arima["mape"], 4), periodo),
           ("NAIVE", round(met_naive["rmse"], 4), round(met_naive["mae"], 4), round(met_naive["mape"], 4), periodo)])
print(f"Guardadas {len(rows)} filas ARIMA y {len(rows_naive)} NAIVE.")
'''),
("md", "## 7. Comparación Prophet vs ARIMA vs referencia y elección del modelo"),
("code", r'''
comp = read_sql("SELECT modelo, rmse, mae, mape FROM gold.metricas_pronostico ORDER BY rmse")
comp["mejora_vs_naive_%"] = (1 - comp.rmse / float(comp.loc[comp.modelo == "NAIVE", "rmse"].iloc[0])) * 100
print(comp.round(2).to_string(index=False))
ganador = comp.loc[comp.modelo != "NAIVE"].iloc[0]["modelo"]
print(f"\nModelo elegido para D1 (menor RMSE en prueba): {ganador}")

pp = read_sql("""SELECT modelo, fecha_semana, conjunto, valor_real, valor_predicho, limite_inferior, limite_superior
                 FROM gold.pronostico_ventas_semanal WHERE conjunto IN ('PRUEBA','FUTURO') ORDER BY fecha_semana""")
pp["fecha_semana"] = pd.to_datetime(pp["fecha_semana"])
fig, ax = plt.subplots(figsize=(12, 5))
hist = df[df.ds >= df.ds.max() - pd.Timedelta(weeks=40)]
ax.plot(hist.ds, hist.y, color="black", lw=1.5, label="Real")
for mod, col in [("PROPHET", "tab:orange"), ("ARIMA", "tab:purple"), ("NAIVE", "gray")]:
    s = pp[pp.modelo == mod]
    ax.plot(s.fecha_semana, s.valor_predicho, color=col, lw=2 if mod != "NAIVE" else 1,
            ls="-" if mod != "NAIVE" else ":", label=mod)
    if mod != "NAIVE":
        ax.fill_between(s.fecha_semana, s.limite_inferior, s.limite_superior, color=col, alpha=0.12)
ax.axvline(test.ds.min(), color="gray", ls="--"); ax.axvline(df.ds.max(), color="gray", ls=":")
ax.set_title("Real vs Prophet vs ARIMA (prueba + 8 semanas futuras, IC 95 %)"); ax.set_ylabel("BRL")
ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, _: f"{v/1000:,.0f}k"))
ax.legend(loc="upper left")
plt.tight_layout(); plt.savefig(FIG_DIR / "02_comparacion_pronosticos.png", dpi=150); plt.show()
'''),
]

# ---------------------------------------------------------------------------
# 03 K-MEANS
# ---------------------------------------------------------------------------
kmeans_cells = [
("md", r'''
# 03 · Segmentación de clientes con K-Means sobre RFM (decisión D2)

**Decisión D2:** el Gerente de Marketing/CRM decide cada trimestre a qué segmentos dirigir campañas de retención y reactivación.
**Datos:** `gold.vw_mineria_cliente` (una fila por cliente real `customer_unique_id`).
**Variables RFM:** Recencia (días desde la última compra hasta la fecha máxima del DW), Frecuencia (pedidos) y Monetario (venta total).
'''),
("code", COMUN),
("code", r'''
cli = read_sql("""SELECT cliente_sk, customer_unique_id, estado, pedidos, venta_total, ticket_promedio,
                         recencia_dias, puntaje_promedio
                  FROM gold.vw_mineria_cliente""")
for c in ["pedidos", "venta_total", "ticket_promedio", "recencia_dias", "puntaje_promedio"]:
    cli[c] = pd.to_numeric(cli[c], errors="coerce")
print(f"Clientes: {len(cli):,}")
print(cli[["recencia_dias", "pedidos", "venta_total"]].describe().round(2))
print(f"\nClientes con 1 solo pedido: {(cli.pedidos == 1).mean()*100:.1f} %")
'''),
("md", r'''
## 1. Preparación
* Monetario y frecuencia tienen colas largas: se aplica `log1p` para que pocos clientes extremos no dominen las distancias.
* Se estandarizan las tres variables (`StandardScaler`): K-Means usa distancia euclidiana y las escalas son distintas (días vs BRL).
'''),
("code", r'''
from sklearn.preprocessing import StandardScaler
X = pd.DataFrame({"R": cli.recencia_dias, "F": np.log1p(cli.pedidos), "M": np.log1p(cli.venta_total)})
Xs = StandardScaler().fit_transform(X)
'''),
("md", r'''
## 2. Elección de k (codo + silueta)
La silueta se calcula sobre una muestra aleatoria fija de 20 000 clientes (el cálculo completo es O(n²)). Se evalúa k = 2…8.
'''),
("code", r'''
from sklearn.cluster import KMeans
from sklearn.metrics import silhouette_score, davies_bouldin_score, calinski_harabasz_score
rng = np.random.RandomState(SEED)
idx = rng.choice(len(Xs), size=min(20000, len(Xs)), replace=False)
filas = []
for k in range(2, 9):
    km = KMeans(n_clusters=k, n_init=10, random_state=SEED).fit(Xs)
    filas.append({"k": k, "inercia": km.inertia_,
                  "silueta": silhouette_score(Xs[idx], km.labels_[idx]),
                  "davies_bouldin": davies_bouldin_score(Xs[idx], km.labels_[idx])})
evalk = pd.DataFrame(filas)
print(evalk.round(4).to_string(index=False))
'''),
("md", r'''
**Regla de elección:** k = 2 suele obtener la silueta más alta solo porque separa a los clientes recurrentes del resto; no es accionable para marketing (se necesitan al menos 3 grupos con acciones distintas). Se elige el k ≥ 3 con mayor silueta.
'''),
("code", r'''
cand = evalk[evalk.k >= 3].sort_values("silueta", ascending=False)
K = int(cand.iloc[0].k)
km = KMeans(n_clusters=K, n_init=20, random_state=SEED).fit(Xs)
cli["cluster"] = km.labels_
sil = silhouette_score(Xs[idx], km.labels_[idx]); dbi = davies_bouldin_score(Xs[idx], km.labels_[idx])
chi = calinski_harabasz_score(Xs, km.labels_)
print(f"k elegido = {K} | silueta = {sil:.4f} | Davies-Bouldin = {dbi:.4f} | Calinski-Harabasz = {chi:,.0f} | inercia = {km.inertia_:,.0f}")

fig, axes = plt.subplots(1, 2, figsize=(12, 3.8))
axes[0].plot(evalk.k, evalk.inercia, marker="o"); axes[0].set_title("Método del codo (inercia)"); axes[0].set_xlabel("k")
axes[1].plot(evalk.k, evalk.silueta, marker="o", color="tab:green"); axes[1].axvline(K, color="red", ls="--")
axes[1].set_title("Coeficiente de silueta"); axes[1].set_xlabel("k")
plt.tight_layout(); plt.savefig(FIG_DIR / "03_kmeans_eleccion_k.png", dpi=150); plt.show()
'''),
("md", r'''
## 3. Perfil de los segmentos y etiqueta de negocio
La etiqueta se asigna con reglas sobre los centroides (no a mano): el grupo con mayor frecuencia = **Recurrentes (VIP)**; entre los de compra única, el más reciente = **Nuevos / activos**, el más antiguo = **En riesgo / dormidos**; el resto según su monto (**Alto valor** / **Bajo valor**).
'''),
("code", r'''
perfil = cli.groupby("cluster").agg(clientes=("cliente_sk", "size"), recencia=("recencia_dias", "mean"),
                                     pedidos=("pedidos", "mean"), venta_prom=("venta_total", "mean"),
                                     venta_total=("venta_total", "sum"), puntaje=("puntaje_promedio", "mean"))
perfil["pct_clientes"] = perfil.clientes / perfil.clientes.sum() * 100
perfil["pct_ingreso"] = perfil.venta_total / perfil.venta_total.sum() * 100

etiqueta = {}
restantes = list(perfil.index)
vip = perfil.pedidos.idxmax(); etiqueta[vip] = "Recurrentes (VIP)"; restantes.remove(vip)
if restantes:
    p = perfil.loc[restantes]
    if len(restantes) >= 3:
        nuevo = p.recencia.idxmin(); etiqueta[nuevo] = "Nuevos / activos"; restantes.remove(nuevo)
        p = perfil.loc[restantes]
        riesgo = p.recencia.idxmax(); etiqueta[riesgo] = "En riesgo / dormidos"; restantes.remove(riesgo)
    p = perfil.loc[restantes].sort_values("venta_prom", ascending=False)
    nombres = ["Alto valor", "Bajo valor"] if len(p) == 2 else (["Compra única"] if len(p) == 1 else
              [f"Grupo {i+1}" for i in range(len(p))])
    for cl, nom in zip(p.index, nombres):
        etiqueta[cl] = nom
perfil["segmento"] = perfil.index.map(etiqueta)
cli["segmento"] = cli.cluster.map(etiqueta)
print(perfil[["segmento", "clientes", "pct_clientes", "recencia", "pedidos", "venta_prom", "pct_ingreso", "puntaje"]]
      .round(2).sort_values("pct_ingreso", ascending=False).to_string())
'''),
("code", r'''
fig, axes = plt.subplots(1, 2, figsize=(13, 4.5))
orden_seg = perfil.sort_values("pct_ingreso", ascending=False).segmento
colores = dict(zip(orden_seg, plt.cm.Set2.colors))
muestra = cli.iloc[idx]
for seg, g in muestra.groupby("segmento"):
    axes[0].scatter(g.recencia_dias, g.venta_total, s=6, alpha=0.5, color=colores[seg], label=seg)
axes[0].set_yscale("log"); axes[0].set_xlabel("Recencia (días)"); axes[0].set_ylabel("Venta total (BRL, log)")
axes[0].set_title("Clientes por segmento (muestra 20 000)"); axes[0].legend(markerscale=3, fontsize=9)
pv = perfil.set_index("segmento").loc[orden_seg, ["pct_clientes", "pct_ingreso"]]
pv.plot(kind="bar", ax=axes[1], color=["tab:blue", "tab:green"], rot=15)
axes[1].set_title("% de clientes vs % de ingreso por segmento"); axes[1].set_ylabel("%"); axes[1].set_xlabel("")
plt.tight_layout(); plt.savefig(FIG_DIR / "03_kmeans_segmentos.png", dpi=150); plt.show()
'''),
("md", "## 4. Puntajes RFM (cuartiles) y persistencia en la capa Oro"),
("code", r'''
cli["r_score"] = pd.qcut(cli.recencia_dias.rank(method="first"), 4, labels=[4, 3, 2, 1]).astype(int)
cli["f_score"] = pd.qcut(cli.pedidos.rank(method="first"), 4, labels=[1, 2, 3, 4]).astype(int)
cli["m_score"] = pd.qcut(cli.venta_total.rank(method="first"), 4, labels=[1, 2, 3, 4]).astype(int)
rows = list(cli[["cliente_sk", "customer_unique_id", "cluster", "segmento", "r_score", "f_score", "m_score",
                 "recencia_dias", "pedidos", "venta_total"]].itertuples(index=False, name=None))
delete("gold.segmento_cliente")
insert_df("gold.segmento_cliente", ["cliente_sk", "customer_unique_id", "cluster_id", "segmento", "r_score",
                                    "f_score", "m_score", "recencia_dias", "frecuencia", "monetario"], rows)
delete("gold.metricas_clustering", "algoritmo = ?", ["KMEANS"])
insert_df("gold.metricas_clustering", ["algoritmo", "n_clusters", "silhouette", "inertia"],
          [("KMEANS", K, round(sil, 4), round(km.inertia_, 4))])
print(f"Guardados {len(rows):,} clientes en gold.segmento_cliente y 1 fila en gold.metricas_clustering.")
'''),
]

# ---------------------------------------------------------------------------
# 04 ARBOL DE DECISION
# ---------------------------------------------------------------------------
arbol_cells = [
("md", r'''
# 04 · Riesgo de entrega tardía con Árbol de decisión (decisión D3)

**Decisión D3:** el Gerente de Operaciones/Logística decide cada semana qué pedidos priorizar (seguimiento, transportista, aviso al cliente) por su riesgo de llegar después de la fecha prometida.
**Clase:** `entregado_a_tiempo` (1 = a tiempo, 0 = tarde). La clase de interés para la decisión es **tarde**, por eso las métricas se reportan para esa clase.

**Sin fuga de información:** solo se usan variables conocidas al momento de la compra (no se usan días reales de entrega, retraso ni reseña).
'''),
("code", COMUN),
("code", r'''
SQL = """
WITH vend AS (   -- vendedor del primer ítem del pedido (conocido al comprar)
    SELECT i.order_id, v.estado AS estado_vendedor, v.latitud AS lat_v, v.longitud AS lon_v,
           ROW_NUMBER() OVER (PARTITION BY i.order_id ORDER BY i.order_item_id) AS rn
    FROM gold.fact_ventas_items i
    JOIN gold.dim_vendedor v ON v.vendedor_sk = i.vendedor_sk
), agg_item AS (
    SELECT i.order_id,
           COUNT(DISTINCT i.vendedor_sk) AS n_vendedores,
           SUM(ISNULL(p.peso_gramos, 0)) AS peso_total_g
    FROM gold.fact_ventas_items i
    JOIN gold.dim_producto p ON p.producto_sk = i.producto_sk
    GROUP BY i.order_id
)
SELECT f.order_id, c.estado AS estado_cliente, t.mes, t.dia_semana_iso, t.es_fin_de_semana, t.es_feriado,
       f.cantidad_items, f.valor_productos, f.valor_flete, f.cuotas_maximas,
       DATEDIFF(DAY, f.fecha_compra, f.fecha_entrega_estimada) AS dias_prometidos,
       vd.estado_vendedor, ai.n_vendedores, c.latitud AS lat_c, c.longitud AS lon_c, vd.lat_v, vd.lon_v,
       ai.peso_total_g, CAST(f.entregado_a_tiempo AS INT) AS clase
FROM gold.fact_pedidos f
JOIN gold.dim_cliente c ON c.cliente_sk = f.cliente_sk
JOIN gold.dim_tiempo  t ON t.fecha_key  = f.fecha_pedido_key
LEFT JOIN vend vd ON vd.order_id = f.order_id AND vd.rn = 1
LEFT JOIN agg_item ai ON ai.order_id = f.order_id
"""
ped = read_sql(SQL)
num = ["mes", "dia_semana_iso", "es_fin_de_semana", "es_feriado", "cantidad_items", "valor_productos", "valor_flete",
       "cuotas_maximas", "dias_prometidos", "n_vendedores", "lat_c", "lon_c", "lat_v", "lon_v", "peso_total_g", "clase"]
for c in num:
    ped[c] = pd.to_numeric(ped[c], errors="coerce")
print(f"Pedidos leídos: {len(ped):,} | con clase: {ped.clase.notna().sum():,}")
print(ped.clase.value_counts(dropna=False).rename({1: "a tiempo", 0: "tarde"}))
'''),
("md", r'''
## 1. Preparación (variables derivadas)
* `distancia_km`: distancia haversine cliente–vendedor (coordenadas de `dim_cliente` y `dim_vendedor`).
* `mismo_estado`: 1 si cliente y vendedor están en el mismo estado.
* `ratio_flete`: flete / valor de productos (proxy de volumen y lejanía).
* Estados del cliente y del vendedor con *one-hot encoding*; nulos numéricos con la mediana.
'''),
("code", r'''
def haversine(lat1, lon1, lat2, lon2):
    lat1, lon1, lat2, lon2 = map(np.radians, [lat1, lon1, lat2, lon2])
    a = np.sin((lat2-lat1)/2)**2 + np.cos(lat1)*np.cos(lat2)*np.sin((lon2-lon1)/2)**2
    return 6371 * 2 * np.arcsin(np.sqrt(a))

ped["distancia_km"] = haversine(ped.lat_c, ped.lon_c, ped.lat_v, ped.lon_v)
ped["mismo_estado"] = (ped.estado_cliente == ped.estado_vendedor).astype(int)
ped["ratio_flete"] = ped.valor_flete / ped.valor_productos.replace(0, np.nan)
ped["estado_vendedor"] = ped.estado_vendedor.fillna("DESCONOCIDO")
ped["estado_cliente"] = ped.estado_cliente.fillna("DESCONOCIDO")

NUM = ["mes", "dia_semana_iso", "es_fin_de_semana", "es_feriado", "cantidad_items", "valor_productos", "valor_flete",
       "cuotas_maximas", "dias_prometidos", "n_vendedores", "peso_total_g", "distancia_km", "mismo_estado", "ratio_flete"]
CAT = ["estado_cliente", "estado_vendedor"]
datos = ped[ped.clase.notna()].copy()
X, y_tarde = datos[NUM + CAT], (datos.clase == 0).astype(int)   # 1 = TARDE (clase de interés)
print(f"Filas para modelar: {len(datos):,} | tasa de entregas tardías: {y_tarde.mean()*100:.2f} %")
'''),
("md", r'''
## 2. Entrenamiento con búsqueda de hiperparámetros
* División estratificada 70 / 30 con semilla fija.
* `class_weight="balanced"`: solo ~8 % de los pedidos llega tarde; sin ponderar, el árbol aprendería a decir siempre "a tiempo".
* `GridSearchCV` (5 pliegues estratificados) sobre profundidad y tamaño mínimo de hoja, optimizando **F1 de la clase tarde**.
'''),
("code", r'''
from sklearn.compose import ColumnTransformer
from sklearn.pipeline import Pipeline
from sklearn.impute import SimpleImputer
from sklearn.preprocessing import OneHotEncoder
from sklearn.tree import DecisionTreeClassifier
from sklearn.model_selection import train_test_split, GridSearchCV, StratifiedKFold

X_tr, X_te, y_tr, y_te = train_test_split(X, y_tarde, test_size=0.30, stratify=y_tarde, random_state=SEED)
pre = ColumnTransformer([("num", SimpleImputer(strategy="median"), NUM),
                         ("cat", OneHotEncoder(handle_unknown="ignore", min_frequency=50), CAT)])
pipe = Pipeline([("pre", pre), ("clf", DecisionTreeClassifier(class_weight="balanced", random_state=SEED))])
grid = GridSearchCV(pipe, {"clf__max_depth": [4, 6, 8, 10, 12], "clf__min_samples_leaf": [50, 200, 500]},
                    scoring="f1", cv=StratifiedKFold(5, shuffle=True, random_state=SEED), n_jobs=-1)
grid.fit(X_tr, y_tr)
print("Mejores hiperparámetros:", grid.best_params_, f"| F1 (CV) = {grid.best_score_:.4f}")
res = pd.DataFrame(grid.cv_results_)[["param_clf__max_depth", "param_clf__min_samples_leaf", "mean_test_score"]]
print(res.sort_values("mean_test_score", ascending=False).head(6).round(4).to_string(index=False))
'''),
("md", "## 3. Evaluación en el conjunto de prueba (30 %)"),
("code", r'''
from sklearn.metrics import (accuracy_score, precision_score, recall_score, f1_score, roc_auc_score,
                             confusion_matrix, classification_report)
arbol = grid.best_estimator_
p_te = arbol.predict_proba(X_te)[:, 1]
yhat = (p_te >= 0.5).astype(int)
met = {"exactitud": accuracy_score(y_te, yhat), "precision": precision_score(y_te, yhat),
       "sensibilidad": recall_score(y_te, yhat), "f1": f1_score(y_te, yhat), "auc": roc_auc_score(y_te, p_te)}
cm = confusion_matrix(y_te, yhat)  # filas: real (0 a tiempo, 1 tarde)
print(" | ".join(f"{k}={v:.4f}" for k, v in met.items()))
print(classification_report(y_te, yhat, target_names=["a tiempo", "tarde"], digits=4))

# Lift: ¿cuántos retrasos captura el 20 % de pedidos con más riesgo?
orden = np.argsort(-p_te); top = orden[: int(0.2 * len(orden))]
captura20 = y_te.values[top].sum() / y_te.sum() * 100
print(f"Revisando el 20 % de pedidos con mayor riesgo se captura el {captura20:.1f} % de los retrasos "
      f"(tasa de retraso en ese grupo: {y_te.values[top].mean()*100:.1f} % vs {y_te.mean()*100:.1f} % general)")
'''),
("code", r'''
import seaborn as sns
from sklearn.metrics import RocCurveDisplay
fig, axes = plt.subplots(1, 3, figsize=(16, 4.5))
sns.heatmap(cm, annot=True, fmt=",d", cmap="Blues", cbar=False, ax=axes[0],
            xticklabels=["A tiempo", "Tarde"], yticklabels=["A tiempo", "Tarde"])
axes[0].set_xlabel("Predicho"); axes[0].set_ylabel("Real"); axes[0].set_title("Matriz de confusión (prueba)")
RocCurveDisplay.from_predictions(y_te, p_te, ax=axes[1], name="Árbol"); axes[1].plot([0, 1], [0, 1], "k--", lw=0.8)
axes[1].set_title(f"Curva ROC (AUC = {met['auc']:.3f})")
nombres = arbol.named_steps["pre"].get_feature_names_out()
imp = pd.Series(arbol.named_steps["clf"].feature_importances_, index=nombres)
imp.index = imp.index.str.replace("num__", "").str.replace("cat__", "")
imp.sort_values().tail(10).plot(kind="barh", ax=axes[2], color="tab:green")
axes[2].set_title("Top 10 variables (importancia)")
plt.tight_layout(); plt.savefig(FIG_DIR / "04_arbol_evaluacion.png", dpi=150); plt.show()
print(imp.sort_values(ascending=False).head(10).round(4))
'''),
("code", r'''
from sklearn.tree import plot_tree
fig, ax = plt.subplots(figsize=(18, 7))
clf = arbol.named_steps["clf"]
plot_tree(clf, max_depth=2, feature_names=list(imp.index), class_names=["a tiempo", "tarde"],
          filled=True, rounded=True, fontsize=10, impurity=False, proportion=True, ax=ax)
ax.set_title("Primeros niveles del árbol (reglas interpretables)")
plt.tight_layout(); plt.savefig(FIG_DIR / "04_arbol_reglas.png", dpi=130); plt.show()
'''),
("md", r'''
## 4. Modelo final y persistencia en la capa Oro
Se reentrena con todos los pedidos etiquetados y se puntúan **todos** los pedidos (también los aún no entregados, con `clase_real` NULL).
En `gold.clase_entrega`: `clase_predicha` = 1 si se predice **a tiempo** (convención del esquema) y `probabilidad` = probabilidad de llegar **a tiempo**; el riesgo de retraso es `1 − probabilidad`.
'''),
("code", r'''
final = grid.best_estimator_.fit(X, y_tarde)
p_tarde_all = final.predict_proba(ped[NUM + CAT])[:, 1]
rows = [(oid, int(pt < 0.5), round(float(1 - pt), 4), None if pd.isna(c) else int(c))
        for oid, pt, c in zip(ped.order_id, p_tarde_all, ped.clase)]
delete("gold.clase_entrega")
insert_df("gold.clase_entrega", ["order_id", "clase_predicha", "probabilidad", "clase_real"], rows)
cm_txt = f"clase+=tarde; [[TN,FP],[FN,TP]]={cm.tolist()}; AUC={met['auc']:.4f}"
delete("gold.metricas_clasificacion", "algoritmo = ?", ["ARBOL_DECISION"])
insert_df("gold.metricas_clasificacion", ["algoritmo", "exactitud", "precision_modelo", "sensibilidad", "f1", "matriz_confusion"],
          [("ARBOL_DECISION", round(met["exactitud"], 4), round(met["precision"], 4), round(met["sensibilidad"], 4),
            round(met["f1"], 4), cm_txt)])
alto = (p_tarde_all >= 0.5).sum()
print(f"Guardadas {len(rows):,} predicciones en gold.clase_entrega; {alto:,} pedidos marcados con riesgo alto.")
'''),
]

for nombre, celdas in [("01_prophet", prophet_cells), ("02_arima_y_comparacion", arima_cells),
                       ("03_kmeans", kmeans_cells), ("04_arbol_decision", arbol_cells)]:
    nbf.write(nb(celdas), HERE / f"{nombre}.ipynb")
    print("creado", nombre)
