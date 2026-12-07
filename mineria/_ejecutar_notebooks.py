"""Ejecuta los 4 notebooks de principio a fin, en orden (R9).

Uso (desde la carpeta mineria/):
    py -m pip install -r requirements.txt
    set OLIST_SQL_SERVER=localhost\\SQLEXPRESS   (solo si la instancia no es 'localhost')
    py _ejecutar_notebooks.py
"""
import sys
import time
from pathlib import Path

import nbformat
from nbclient import NotebookClient

HERE = Path(__file__).resolve().parent
NOTEBOOKS = ["01_prophet", "02_arima_y_comparacion", "03_kmeans", "04_arbol_decision"]

sel = sys.argv[1:] or NOTEBOOKS
for nombre in NOTEBOOKS:
    if nombre not in sel:
        continue
    ruta = HERE / f"{nombre}.ipynb"
    nb = nbformat.read(ruta, as_version=4)
    t0 = time.time()
    NotebookClient(nb, timeout=1800, kernel_name="python3", resources={"metadata": {"path": str(HERE)}}).execute()
    nbformat.write(nb, ruta)
    print(f"OK  {nombre}  ({time.time() - t0:,.0f} s)", flush=True)
