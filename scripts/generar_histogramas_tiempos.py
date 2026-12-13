"""Histogramas de las 500 mediciones conservadas, sin repetir el experimento.

Requiere NumPy y Matplotlib. Desde la raíz de la Memoria:
    python scripts/generar_histogramas_tiempos.py

Se muestran cinco histogramas con los mismos intervalos y escalas. No se
ajusta una distribución normal ni se eliminan observaciones. La mediana se
calcula con los valores originales, antes de redondearlos para la tabla.
Título, numeración y fuente de la figura se mantienen en LaTeX.
Los archivos de la medición original se leen sin modificarlos.
"""

from collections import Counter
import csv
import hashlib
import io
import json
from pathlib import Path
import platform
import statistics

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import FuncFormatter, MaxNLocator
import numpy as np


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "Investigacion" / "rendimiento_matching_2026-12-11"
AUDIT = ROOT / "Investigacion" / "figura_tiempos_matching_2026-12-13"
DESTINATION = ROOT / "Figuras" / "tiempos_matching_geometrico"
BLUE = "#2e63a3"
GREEN = "#267d59"
INK = "#252d33"
GREY = "#68737d"
BIN_WIDTH_MS = 0.025
LIMITS_MS = (0.15, 1.50)
CASE_NAMES = {
    "complete": "Ciruela",
    "multiple-sites": "Naranja",
    "partial": "Cereza",
    "no-supply": "Tomate",
    "mixed": "Tres productos",
}


def spanish(value, decimals=3):
    return f"{value:.{decimals}f}".replace(".", ",")


def main():
    csv_bytes = (SOURCE / "mediciones.csv").read_bytes()
    json_bytes = (SOURCE / "mediciones.json").read_bytes()
    rows = list(csv.DictReader(io.StringIO(csv_bytes.decode("utf-8-sig"))))
    measurement = json.loads(json_bytes)
    expected = Counter(
        (r["caso"], int(r["ronda"]), int(r["posicion"]), float(r["duracion_ms"]))
        for r in measurement["observations"]
    )
    actual = Counter(
        (r["caso"], int(r["ronda"]), int(r["posicion"]), float(r["duracion_ms"]))
        for r in rows
    )
    if actual != expected or len(rows) != 500:
        raise ValueError("El CSV no coincide con las 500 observaciones originales.")
    cases = measurement["cases"]
    if {c["key"] for c in cases} != set(CASE_NAMES):
        raise ValueError("Los casos no coinciden con los cinco del ensayo.")

    bins = np.linspace(*LIMITS_MS, 55)
    if not np.allclose(np.diff(bins), BIN_WIDTH_MS):
        raise ValueError("Los intervalos no tienen la amplitud declarada.")
    summaries = []
    for index, case in enumerate(cases, 1):
        values = np.array([float(r["duracion_ms"]) for r in rows if r["caso"] == case["key"]])
        if len(values) != 100 or not np.all(np.isfinite(values)):
            raise ValueError("Cada caso debe contener cien mediciones finitas.")
        if np.any(values < bins[0]) or np.any(values > bins[-1]):
            raise ValueError("Hay mediciones fuera del intervalo del gráfico.")
        counts, _ = np.histogram(values, bins=bins)
        if int(counts.sum()) != len(values):
            raise ValueError("El histograma no contiene todas las observaciones.")
        summaries.append({
            "caso": case["key"], "numero_caso": f"{index:02d}",
            "candidatos": case["candidateCombinations"], "muestras": len(values),
            "mediana_ms": statistics.median(values),
            "minimo_ms": float(values.min()), "maximo_ms": float(values.max()),
            "conteos": counts.tolist(), "values": values,
        })

    plt.rcParams.update({
        "font.family": "DejaVu Sans", "font.size": 10.5,
        "axes.labelcolor": INK, "text.color": INK,
        "xtick.color": GREY, "ytick.color": GREY,
        "axes.edgecolor": GREY, "axes.spines.top": False,
        "axes.spines.right": False, "pdf.fonttype": 42,
        "svg.fonttype": "none", "axes.unicode_minus": False,
    })
    fig, axes = plt.subplots(5, 1, figsize=(6.2, 7.3), sharex=True, sharey=True)
    fig.subplots_adjust(left=0.105, right=0.985, top=0.95, bottom=0.16, hspace=0.52)
    maximum_count = max(max(r["conteos"]) for r in summaries)
    y_max = (maximum_count // 10 + 1) * 10
    for ax, summary in zip(axes, summaries):
        values = summary["values"]
        ax.hist(values, bins=bins, color=BLUE, alpha=0.76,
                edgecolor=BLUE, linewidth=0.45)
        ax.axvline(summary["mediana_ms"], color=GREEN, linestyle=(0, (4, 2)),
                   linewidth=1.1)
        ax.set_xlim(*LIMITS_MS)
        ax.set_ylim(0, y_max)
        ax.yaxis.set_major_locator(MaxNLocator(nbins=3, integer=True))
        ax.grid(axis="y", color="#e3e7ea", linewidth=0.5)
        ax.set_axisbelow(True)
        ax.text(0, 1.08,
                f"Caso {summary['numero_caso']} · {CASE_NAMES[summary['caso']]}",
                transform=ax.transAxes, fontsize=10.5, fontweight="bold")
        ax.text(1, 1.08, f"Mediana: {spanish(summary['mediana_ms'])} ms",
                transform=ax.transAxes, fontsize=9.8, color=GREEN, ha="right")
        ax.tick_params(axis="both", labelsize=9, length=3)
    axes[-1].set_xticks(np.arange(0.2, 1.51, 0.2))
    axes[-1].xaxis.set_major_formatter(FuncFormatter(lambda value, _: spanish(value, 1)))
    axes[-1].set_xlabel("Tiempo de cálculo (ms)", labelpad=7)
    fig.supylabel("Número de mediciones", x=0.012, fontsize=10.5)
    fig.text(0.5, 0.02,
             "100 mediciones por caso · Intervalos de 0,025 ms\n"
             "Línea discontinua: mediana · Se conservan todos los valores",
             ha="center", va="bottom", fontsize=9, color=GREY, linespacing=1.45)

    DESTINATION.parent.mkdir(exist_ok=True)
    fig.savefig(DESTINATION.with_suffix(".pdf"), metadata={
        "Title": "Distribución de los tiempos del cálculo geométrico",
        "Author": "Elaboración propia",
        "Subject": "Quinientas observaciones conservadas, cien por caso",
    })
    fig.savefig(DESTINATION.with_suffix(".svg"))
    fig.savefig(DESTINATION.with_suffix(".png"), dpi=220)
    plt.close(fig)

    AUDIT.mkdir(parents=True, exist_ok=True)
    table_rows = [
        f"{r['numero_caso']} & {r['candidatos']} & {spanish(r['mediana_ms'])} & "
        f"{spanish(r['minimo_ms'])}--{spanish(r['maximo_ms'])} " + r"\\"
        for r in summaries
    ]
    (AUDIT / "tabla_resumida.tex").write_text("\n".join(table_rows) + "\n", encoding="utf-8")
    record = {
        "fuentes": {str(SOURCE / name): hashlib.sha256(raw).hexdigest()
                    for name, raw in [("mediciones.csv", csv_bytes), ("mediciones.json", json_bytes)]},
        "python": platform.python_version(), "matplotlib": matplotlib.__version__,
        "numpy": np.__version__, "observaciones": len(rows), "descartadas": 0,
        "intervalos_ms": bins.tolist(), "amplitud_intervalo_ms": BIN_WIDTH_MS,
        "ajuste_normal": False,
        "casos": [{k: v for k, v in r.items() if k != "values"} for r in summaries],
        "repeticion_del_experimento": False,
    }
    (AUDIT / "registro_grafico.json").write_text(
        json.dumps(record, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Generados PDF, SVG y PNG: {DESTINATION}")
    print(f"Observaciones representadas: {len(rows)}; descartadas: 0")


if __name__ == "__main__":
    main()
