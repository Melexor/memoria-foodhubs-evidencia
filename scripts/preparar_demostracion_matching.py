"""Inventaría fuentes versionadas para evaluar el matching; no ejecuta la app ni SQL."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import unicodedata


COMMIT = "77e5fd0cbf6ab7c7b8de24cd2cd209af83b2736e"
SOURCES = [
    "datasets/ciren/productores_ciren_rm_40.json",
    "datasets/ciren/productores_ciren_rm_40.metadata.json",
    "datasets/concessionaires/concesionarias_rm.json",
    "datasets/concessionaires/pae_rm_source.json",
    "datasets/demo/dispersed-hubs.json",
    "datasets/demo/matching-demands.json",
    "supabase/seeds/food-hubs.sql",
    "scripts/seed-matching.mjs",
    "scripts/seed-demo-demands.mjs",
    "scripts/lib/pilot-producer.mjs",
    "scripts/lib/demo-demand-id.mjs",
]


def normalize(value):
    return "".join(c for c in unicodedata.normalize("NFD", value.strip())
                   if not unicodedata.combining(c)).upper()


def prepare(code, output):
    contents = {}
    manifest = []
    for name in SOURCES:
        data = subprocess.run(
            ["git", "-C", str(code), "show", f"{COMMIT}:{name}"],
            check=True, capture_output=True,
        ).stdout
        target = output / "fuentes" / name
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.exists() and target.read_bytes() != data:
            raise ValueError(f"La copia existente difiere del commit: {name}")
        target.write_bytes(data)
        contents[name] = data.decode("utf-8")
        manifest.append({"archivo": name, "bytes": len(data),
                         "sha256": hashlib.sha256(data).hexdigest(),
                         "url": f"https://github.com/Melexor/foodhubsApp/blob/{COMMIT}/{name}"})

    parcels = json.loads(contents[SOURCES[0]])
    warehouses = json.loads(contents[SOURCES[2]])
    hubs = json.loads(contents[SOURCES[4]])
    demands = json.loads(contents[SOURCES[5]])
    seed = contents["scripts/seed-matching.mjs"]
    # Se comprueban las expresiones del cargador para evitar aplicarlas a otra versión.
    if "250 + (index % 5) * 100" not in seed or "450 + (index % 7) * 90" not in seed:
        raise ValueError("Cambió la regla de cantidades o precios; revisar antes de preparar.")
    producer_policy = contents["scripts/lib/pilot-producer.mjs"]
    communes = re.findall(r"normalized === '([^']+)'", producer_policy)
    if set(communes) != {"PAINE", "MELIPILLA"}:
        raise ValueError("La política de vínculos de demostración requiere revisión.")
    fruit_block = seed.split("const fruits = {", 1)[1].split("};", 1)[0]
    fruits = {key.strip("'"): value for key, value in re.findall(
        r"('[^']+'|[A-Z_]+):\s*'([^']+)'", fruit_block)}
    offers = []
    for index, parcel in enumerate(sorted(parcels, key=lambda row: row["objectid"])):
        if normalize(parcel["comuna"]) not in communes:
            continue
        offers.append({"predio_objectid": parcel["objectid"], "comuna": parcel["comuna"],
                       "producto": fruits[parcel["especies"][0]], "unidad": "kg",
                       "cantidad_sintetica": 250 + (index % 5) * 100,
                       "precio_sintetico": 450 + (index % 7) * 90})
    capacities = dict(re.findall(
        r"^\('([0-9a-f-]{36})'.*,\s*([0-9]+(?:\.[0-9]+)?)\)[,;]?$",
        contents["supabase/seeds/food-hubs.sql"], re.MULTILINE))
    for hub in hubs:
        hub["capacity_kg"] = float(capacities[hub["databaseId"]])
    by_warehouse = {row["id_bodega"]: row for row in warehouses}
    destinations = [by_warehouse[row["warehouse"]] for row in demands]
    inventory = {
        "commit": COMMIT,
        "estado": "Preparación documental; no se ejecutaron matching ni grafos",
        "fuentes": manifest,
        "predios_catalogo": len(parcels),
        "ofertas_fruticolas_generadas": offers,
        "nota_ofertas": "Disponibilidad comercial y vínculos organizacionales sintéticos; no son ofertas reales de CIREN. No incluye ofertas iniciales de papa que no atienden los productos de estas cinco demandas.",
        "bodegas_catalogo": len(warehouses),
        "destinos_utilizados": destinations,
        "demandas": demands,
        "nota_expected": "Los campos expected proceden del fixture; son valores esperados y no resultados de una nueva ejecución.",
        "hubs": hubs,
        "estado_inicial_almacenamiento": {
            "fuente": "supabase/seeds/food-hubs.sql",
            "hub_id": hubs[0]["databaseId"],
            "recibido_kg": 300, "reservado_kg": 200,
            "nota": "Los intervalos dependen del instante de carga. Verificar reglas temporales SQL antes de derivar cupos futuros; no equiparar capacidad nominal y disponible.",
        },
        "pendientes": [
            "Elegir y documentar el proveedor de distancias ante accesos no verificados",
            "Fijar instante de referencia y ventana a partir de las reglas del demostrador",
            "Reconstruir el estado inicial y explicitar si cada demanda se evalúa de forma independiente",
            "Ejecutar el motor versionado y conservar propuestas antes de obtener indicadores de grafos",
        ],
    }
    (output / "inventario.json").write_text(
        json.dumps(inventory, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return inventory


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--codigo", type=Path, required=True)
    parser.add_argument("--salida", type=Path, required=True)
    args = parser.parse_args()
    result = prepare(args.codigo.resolve(), args.salida.resolve())
    print(json.dumps({"predios": result["predios_catalogo"],
                      "ofertas": len(result["ofertas_fruticolas_generadas"]),
                      "demandas": len(result["demandas"]),
                      "hubs": len(result["hubs"]),
                      "fuentes": len(result["fuentes"])}, ensure_ascii=False))
