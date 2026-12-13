"""Cobertura por producto en los cinco casos, en PDF vectorial, SVG y PNG.

Requiere Matplotlib. Desde la raíz de la Memoria:
    python scripts/generar_cobertura_demostracion.py

Lee las cantidades conservadas en cobertura_por_producto.csv y las contrasta
con la cobertura del reporte original del matching. No ejecuta el motor.
Cada barra corresponde a un producto de una demanda independiente; los
tres productos del caso 05 se representan en barras separadas.
Título, numeración y fuente de la figura se mantienen en LaTeX.
"""

import csv
from decimal import Decimal
import hashlib
import io
import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.ticker import FuncFormatter


ROOT = Path(__file__).resolve().parents[1]
EVALUATION = ROOT / "Investigacion" / "evaluacion_matching_77e5fd0"
EXECUTION = EVALUATION / "ejecucion_geometrica"
CSV = EXECUTION / "analisis" / "cobertura_por_producto.csv"
REPORT = EXECUTION / "resultados_matching.json"
DESTINATION = ROOT / "Figuras" / "cobertura_demostracion"
AUDIT = ROOT / "Investigacion" / "figura_cobertura_demostracion_2026-12-13"
CASE_ORDER = ["complete", "multiple-sites", "partial", "no-supply", "mixed"]
BLUE = "#2e63a3"
AMBER = "#d49b36"
INK = "#252d33"
GREY = "#68737d"


def hundredths(value):
    number = Decimal(str(value)) * 100
    if not number.is_finite() or number < 0 or number != number.to_integral_value():
        raise ValueError("Cantidad inválida para representar en centésimas de kg.")
    return int(number)


def number_label(value):
    if value % 100:
        return f"{value / 100:.2f}".replace(".", ",")
    return f"{value // 100:,}".replace(",", ".")


def main():
    csv_bytes, report_bytes = CSV.read_bytes(), REPORT.read_bytes()
    rows = list(csv.DictReader(io.StringIO(csv_bytes.decode("utf-8-sig"))))
    report = json.loads(report_bytes)
    if hashlib.sha256((EVALUATION / "entradas.json").read_bytes()).hexdigest() != report["inputSha256"]:
        raise ValueError("Las entradas no coinciden con las del reporte original.")
    expected = {}
    for case in report["results"]:
        for coverage in case["plan"]["coverage"]:
            if coverage["unit"] != "kg":
                raise ValueError("La cobertura no está expresada en kg.")
            key = (case["key"], coverage["productName"])
            if key in expected:
                raise ValueError("Ítem de cobertura duplicado.")
            expected[key] = tuple(hundredths(coverage[k]) for k in ["requested", "proposed", "shortage"])
    actual = {}
    for row in rows:
        key = (row["caso"], row["producto"])
        if key in actual:
            raise ValueError("Fila de cobertura duplicada.")
        quantities = tuple(hundredths(row[k]) for k in ["solicitado_kg", "asignado_kg", "faltante_kg"])
        if quantities[0] != quantities[1] + quantities[2]:
            raise ValueError("Asignado y faltante no suman lo solicitado.")
        actual[key] = quantities
    if actual != expected or len(rows) != 7 or {r["caso"] for r in rows} != set(CASE_ORDER):
        raise ValueError("Las siete filas no coinciden con las coberturas originales.")
    rows.sort(key=lambda row: CASE_ORDER.index(row["caso"]))
    quantities = [actual[(r["caso"], r["producto"])] for r in rows]
    labels = [f"{CASE_ORDER.index(r['caso']) + 1:02d} · {r['producto']}" for r in rows]
    positions = list(range(len(rows) - 1, -1, -1))
    assigned = [q[1] / 100 for q in quantities]
    shortages = [q[2] / 100 for q in quantities]

    plt.rcParams.update({
        "font.family": "DejaVu Sans", "font.size": 11,
        "text.color": INK, "axes.labelcolor": INK,
        "axes.spines.top": False, "axes.spines.right": False,
        "axes.spines.left": False, "axes.edgecolor": GREY,
        "xtick.color": GREY, "ytick.color": INK,
        "pdf.fonttype": 42, "svg.fonttype": "none",
    })
    fig, ax = plt.subplots(figsize=(6.2, 4.8))
    fig.subplots_adjust(left=0.245, right=0.985, top=0.96, bottom=0.22)
    ax.barh(positions, assigned, height=0.6, color=BLUE,
            edgecolor="white", linewidth=1, label="Asignado")
    ax.barh(positions, shortages, left=assigned, height=0.6, color=AMBER,
            edgecolor="white", linewidth=1, label="Faltante")
    for position, (requested, allocated, missing) in zip(positions, quantities):
        if allocated:
            ax.text(allocated / 200, position, number_label(allocated),
                    ha="center", va="center", color="white", fontsize=10.5,
                    fontweight="bold")
        if missing:
            ax.text((allocated + missing / 2) / 100, position, number_label(missing),
                    ha="center", va="center", color=INK, fontsize=10.5,
                    fontweight="bold")
    ax.set_yticks(positions, labels)
    ax.tick_params(axis="y", length=0, pad=9)
    ax.set_ylim(-0.65, 6.65)
    ax.set_xlim(0, 1050)
    ax.set_xticks(range(0, 1001, 200))
    ax.xaxis.set_major_formatter(FuncFormatter(lambda x, _: f"{x:,.0f}".replace(",", ".")))
    ax.set_xlabel("Cantidad de producto (kg)", labelpad=8)
    ax.grid(axis="x", color="#e3e7ea", linewidth=0.65)
    ax.set_axisbelow(True)
    fig.legend(loc="lower center", bbox_to_anchor=(0.6, 0.025), ncol=2,
               frameon=False, fontsize=10.5, handlelength=1.5, columnspacing=2)

    DESTINATION.parent.mkdir(exist_ok=True)
    fig.savefig(DESTINATION.with_suffix(".pdf"), metadata={
        "Title": "Cantidades asignadas y faltantes por producto y caso",
        "Author": "Elaboración propia",
        "Subject": "Cinco demandas independientes; siete ítems de producto",
    })
    fig.savefig(DESTINATION.with_suffix(".svg"))
    fig.savefig(DESTINATION.with_suffix(".png"), dpi=220)
    plt.close(fig)
    AUDIT.mkdir(parents=True, exist_ok=True)
    record = {
        "fuentes": {str(p.relative_to(ROOT)): hashlib.sha256(raw).hexdigest()
                    for p, raw in [(CSV, csv_bytes), (REPORT, report_bytes)]},
        "commit": report["commit"], "proveedor": report["provider"],
        "casos": 5, "barras": len(rows), "matplotlib": matplotlib.__version__,
        "valores_centesimas_kg": [
            {"caso": r["caso"], "producto": r["producto"],
             "solicitado": q[0], "asignado": q[1], "faltante": q[2]}
            for r, q in zip(rows, quantities)
        ],
        "verificaciones": {"csv_coincide_con_reporte": True,
                           "asignado_mas_faltante_igual_solicitado": True,
                           "productos_separados": True},
        "nuevo_experimento": False,
    }
    (AUDIT / "registro_grafico.json").write_text(
        json.dumps(record, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Generados PDF, SVG y PNG: {DESTINATION}")
    print("Siete barras verificadas contra la cobertura original de los cinco casos.")


if __name__ == "__main__":
    main()
