"""Cantidades del caso 02 por hub y predio, en PDF vectorial, SVG y PNG.

Requiere Matplotlib.
Desde la raíz de la Memoria:
    python scripts/generar_flujos_caso02.py

Lee los grafos del caso multiple-sites de la evaluación geométrica, verifica
sus vínculos con entradas y propuestas y representa sus cantidades originales.
No repite el matching ni los experimentos. Cada barra representa un hub y
sus segmentos representan las cantidades aportadas por los predios.
Título, número y fuente de la figura se mantienen en LaTeX.
"""

import hashlib
import json
from pathlib import Path
import re

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt


ROOT = Path(__file__).resolve().parents[1]
EVALUATION = ROOT / "Investigacion" / "evaluacion_matching_77e5fd0"
SOURCE = EVALUATION / "ejecucion_geometrica" / "analisis" / "grafos_y_verificacion.json"
DESTINATION = ROOT / "Figuras" / "flujos_caso02_demostracion"
AUDIT = ROOT / "Investigacion" / "ajuste_figura_71_barras_2026-12-13"


def kg(hundredths):
    if hundredths % 100:
        raise ValueError("El caso contiene cantidades fraccionarias no previstas en este diseño.")
    return f"{hundredths // 100:,}".replace(",", ".") + " kg"


def read_case():
    raw = SOURCE.read_bytes()
    data = json.loads(raw)
    linked = [
        (EVALUATION / "entradas.json", data["inputSha256"]),
        (EVALUATION / "ejecucion_geometrica" / "resultados_matching.json",
         data["matchingReportSha256"]),
    ]
    for path, expected in linked:
        if hashlib.sha256(path.read_bytes()).hexdigest() != expected:
            raise ValueError(f"La huella no coincide: {path}")
    case = next(c for c in data["casos"] if c["caso"] == "multiple-sites")
    before, after = case["sin_hubs"], case["con_hubs"]
    nodes = {n["id"]: n for n in after["nodes"]}
    warehouses = [n for n in nodes.values() if n["role"] == "B"]
    if len(warehouses) != 1:
        raise ValueError("Se esperaba una bodega.")
    warehouse = warehouses[0]["id"]
    if "PAE_RM_020" not in nodes[warehouse]["name"]:
        raise ValueError("La bodega no corresponde al caso 02.")
    parcels = {int(re.search(r"#(\d+)$", n["name"]).group(1)): n["id"]
               for n in nodes.values() if n["role"] == "P"}
    hubs = {n["name"]: n["id"] for n in nodes.values() if n["role"] == "H"}
    if set(parcels) != {816, 925, 940} or set(hubs) != {"Hub Maipú", "Hub Curacaví"}:
        raise ValueError("Los nodos no corresponden a la disposición del caso 02.")

    def flows(graph):
        result = {}
        for edge in graph["edges"]:
            if len(edge["products"]) != 1:
                raise ValueError("Se esperaba un solo producto por flujo.")
            product = edge["products"][0]
            quantity = product["quantityHundredthsKg"]
            if product["productName"] != "Naranja" or quantity <= 0:
                raise ValueError("El producto o la cantidad no corresponde al caso.")
            if abs(product["quantityKg"] * 100 - quantity) > 1e-7:
                raise ValueError("Las unidades de cantidad no coinciden.")
            key = (edge["source"], edge["target"])
            if key in result:
                raise ValueError("Arista duplicada.")
            result[key] = quantity
        return result

    direct, via = flows(before), flows(after)
    maipu, curacavi = hubs["Hub Maipú"], hubs["Hub Curacaví"]
    expected_edges = {
        (parcels[816], maipu), (parcels[925], curacavi),
        (parcels[940], curacavi), (maipu, warehouse), (curacavi, warehouse),
    }
    if set(direct) != {(p, warehouse) for p in parcels.values()} or set(via) != expected_edges:
        raise ValueError("Los flujos no corresponden a la topología del diagrama.")
    for parcel in parcels.values():
        if direct[(parcel, warehouse)] != sum(q for (s, _), q in via.items() if s == parcel):
            raise ValueError("Cambió la cantidad aportada por un predio.")
    for hub in hubs.values():
        if sum(q for (_, t), q in via.items() if t == hub) != via[(hub, warehouse)]:
            raise ValueError("No se conserva la cantidad en un hub.")
    total = sum(direct.values())
    if sum(q for (_, t), q in via.items() if t == warehouse) != total:
        raise ValueError("No se conserva la cantidad recibida en la bodega.")
    before_points = len({s for s, t in direct if t == warehouse})
    after_points = len({s for s, t in via if t == warehouse})
    indicators = case["indicadores"]
    if (before_points, after_points, total / 100) != (
        indicators["predios_origen"], indicators["hubs_utilizados"], indicators["asignado_kg"]
    ):
        raise ValueError("Los flujos y los indicadores no coinciden.")
    return data, case, parcels, hubs, warehouse, direct, via, total, raw


def main():
    data, case, parcels, hubs, warehouse, direct, via, total, raw = read_case()
    plt.rcParams.update({
        "font.family": "DejaVu Sans", "font.size": 11,
        "axes.spines.top": False, "axes.spines.right": False,
        "axes.spines.left": False, "axes.edgecolor": "#68737d",
        "text.color": "#252d33", "axes.labelcolor": "#252d33",
        "xtick.color": "#68737d", "ytick.color": "#252d33",
        "pdf.fonttype": 42, "svg.fonttype": "none",
    })
    fig, ax = plt.subplots(figsize=(6.2, 3.2))
    fig.subplots_adjust(left=0.17, right=0.985, top=0.81, bottom=0.32)
    hub_order = [hubs["Hub Maipú"], hubs["Hub Curacaví"]]
    positions, lefts = [1, 0], [0, 0]
    colors = {816: "#2e63a3", 925: "#267d59", 940: "#d49b36"}
    segments = []
    for number in [816, 925, 940]:
        quantities = [via.get((parcels[number], h), 0) for h in hub_order]
        widths = [q / 100 for q in quantities]
        ax.barh(positions, widths, left=lefts, height=0.55,
                color=colors[number], edgecolor="white", linewidth=1,
                label=f"Predio #{number}")
        for i, (position, width, quantity) in enumerate(zip(positions, widths, quantities)):
            if quantity:
                ax.text(lefts[i] + width / 2, position, kg(quantity),
                        ha="center", va="center", fontweight="bold",
                        color="#252d33" if number == 940 else "white", fontsize=10.5)
                segments.append({"predio": number, "hub": hub_order[i],
                                 "cantidad_centesimas_kg": quantity})
            lefts[i] += width
    for position, hub, width in zip(positions, hub_order, lefts):
        quantity = via[(hub, warehouse)]
        if abs(width - quantity / 100) > 1e-7:
            raise ValueError("La barra no coincide con la cantidad recibida por el hub.")
        ax.text(width + 12, position, kg(quantity), ha="left", va="center",
                fontsize=11, fontweight="bold")
    ax.set_yticks(positions, ["Maipú", "Curacaví"])
    ax.tick_params(axis="y", length=0, pad=10)
    ax.set_ylim(-0.6, 1.6)
    ax.set_xlim(0, 760)
    ax.set_xticks(range(0, 701, 100))
    ax.set_xlabel("Cantidad de naranja asignada (kg)", labelpad=8)
    ax.grid(axis="x", color="#e3e7ea", linewidth=0.65)
    ax.set_axisbelow(True)
    fig.text(0.56, 0.94, f"Bodega PAE_RM_020 · Total: {kg(total)}",
             ha="center", va="center", fontsize=11, color="#68737d")
    fig.legend(loc="lower center", bbox_to_anchor=(0.55, 0.015), ncol=3,
               frameon=False, fontsize=10, handlelength=1.3, columnspacing=1.2)
    DESTINATION.parent.mkdir(exist_ok=True)
    fig.savefig(DESTINATION.with_suffix(".pdf"), metadata={
        "Title": "Cantidades de naranja por hub y predio de origen en el caso 02",
        "Author": "Elaboración propia",
        "Subject": "Barras apiladas con cantidades originales de la evaluación geométrica",
    })
    fig.savefig(DESTINATION.with_suffix(".svg"))
    fig.savefig(DESTINATION.with_suffix(".png"), dpi=220)
    plt.close(fig)
    AUDIT.mkdir(parents=True, exist_ok=True)
    record = {
        "fuente": str(SOURCE.relative_to(ROOT)),
        "fuente_sha256": hashlib.sha256(raw).hexdigest(),
        "entradas_sha256": data["inputSha256"],
        "propuestas_sha256": data["matchingReportSha256"],
        "commit": data["commit"], "proveedor": data["provider"],
        "ventana": data["window"], "caso": case["caso"],
        "representacion": "Barras horizontales apiladas por predio, una por hub",
        "segmentos": segments, "matplotlib": matplotlib.__version__,
        "indicadores": case["indicadores"], "verificaciones": {
            "conservacion_por_origen": True, "conservacion_por_hub": True,
            "misma_cantidad_en_destino": True, "huellas_de_origen": True,
        },
        "nuevo_experimento": False,
    }
    (AUDIT / "registro_grafico.json").write_text(
        json.dumps(record, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Generados PDF, SVG y PNG: {DESTINATION}")
    print(f"Cantidad conservada: {kg(total)}; puntos: 3 y 2")


if __name__ == "__main__":
    main()
