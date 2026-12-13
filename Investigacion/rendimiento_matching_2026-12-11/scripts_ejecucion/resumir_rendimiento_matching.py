"""Resume tiempos observados sin descartar muestras ni inferir umbrales de servicio."""

import argparse
from collections import Counter
import csv
import hashlib
import json
import math
from pathlib import Path
import platform
import statistics


def quantile(ordered, probability):
    position = (len(ordered) - 1) * probability
    lower, upper = math.floor(position), math.ceil(position)
    return ordered[lower] + (ordered[upper] - ordered[lower]) * (position - lower)


def summarize(source, output):
    raw = source.read_bytes()
    data = json.loads(raw)
    if not data["outputMatchesBaseline"] or not data["inputUnmodified"] or not data["externalHttpDisabled"]:
        raise ValueError("La ejecución no cumple las condiciones del protocolo.")
    cases = data["cases"]
    samples = data["observations"]
    repetitions = data["repetitionsPerCase"]
    if len(samples) != len(cases) * repetitions or data["observationCount"] != len(samples):
        raise ValueError("Cantidad de observaciones inconsistente.")
    for round_number in range(1, repetitions + 1):
        rows = [r for r in samples if r["ronda"] == round_number]
        if {r["caso"] for r in rows} != {c["key"] for c in cases}:
            raise ValueError("Una ronda no contiene todos los casos.")
        if sorted(r["posicion"] for r in rows) != list(range(1, len(cases) + 1)):
            raise ValueError("Posiciones de ronda inválidas.")
    summaries, latex_rows = [], []
    for index, case in enumerate(cases, 1):
        observations = [r for r in samples if r["caso"] == case["key"]]
        values = sorted(r["duracion_ms"] for r in observations)
        if len(values) != repetitions or not all(math.isfinite(v) and v >= 0 for v in values):
            raise ValueError("Tiempos o cantidad de muestras inválidos.")
        row = {"caso": case["key"], "numero_caso": f"{index:02d}", "muestras": len(values),
               "items": case["items"], "candidatos": case["candidateCombinations"],
               "mediana_ms": statistics.median(values), "q1_ms": quantile(values, .25),
               "q3_ms": quantile(values, .75), "minimo_ms": min(values), "maximo_ms": max(values)}
        summaries.append(row)
        number = lambda value: f"{value:.3f}".replace(".", ",")
        latex_rows.append(f"{index:02d} & {row['candidatos']} & {number(row['mediana_ms'])} & "
                          f"{number(row['q1_ms'])}--{number(row['q3_ms'])} & "
                          f"{number(row['minimo_ms'])}--{number(row['maximo_ms'])} " + r"\\")
    output.mkdir(parents=True, exist_ok=True)
    with (output / "resumen.csv").open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(summaries[0]))
        writer.writeheader()
        writer.writerows(summaries)
    report = {"mediciones_sha256": hashlib.sha256(raw).hexdigest(), "python": platform.python_version(),
              "observaciones": len(samples), "descartadas": 0,
              "previas_por_caso_excluidas_del_resumen": data["warmupsPerCase"],
              "estimador_cuartiles": "Interpolación lineal en (n-1)*p con índices desde cero",
              "redondeo_tabla": "Tres decimales de milisegundo; se conservan datos sin ese redondeo",
              "carga_de_otros_procesos_controlada": False,
              "casos": summaries,
              "limites": ["Casos pequeños preexistentes; no es un estudio de escalabilidad",
                          "Sin SQL o red; no mide respuesta de la aplicación",
                          "Máximos observados; no son cotas de ejecuciones futuras",
                          "Sin umbrales de aceptación o inferencia de cumplimiento de un SLA"]}
    (output / "resumen.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    (output / "filas_tabla.txt").write_text("\n".join(latex_rows) + "\n", encoding="utf-8")
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mediciones", type=Path, required=True)
    parser.add_argument("--salida", type=Path, required=True)
    args = parser.parse_args()
    result = summarize(args.mediciones, args.salida)
    print(json.dumps({"observaciones": result["observaciones"], "casos": result["casos"]}, ensure_ascii=False))
