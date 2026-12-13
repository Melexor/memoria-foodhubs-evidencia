"""Reconstruye entradas de demostración sin ejecutar SQL ni calcular asignaciones."""

import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import json
from pathlib import Path
import re
import subprocess
import uuid

from preparar_demostracion_matching import COMMIT


REFERENCE = "2026-12-10T22:40:32.155000-03:00"
# Conversión para estas fechas concretas comprobada con TimeZoneInfo de Windows,
# Pacific SA Standard Time. No se utiliza un desplazamiento fijo para otras fechas.
ARRIVAL = "2026-12-13T09:00:00-03:00"
DEPARTURE = "2026-12-14T09:00:00-03:00"


def seeded_id(prefix, key):
    value = hashlib.sha256((prefix + key).encode("utf-8")).hexdigest()
    return f"{value[:8]}-{value[8:12]}-4{value[13:16]}-a{value[17:20]}-{value[20:32]}"


def utc(value):
    return value.astimezone(timezone.utc).isoformat().replace("+00:00", "Z")


def peak_load(intervals, start, end):
    relevant = [i for i in intervals if i["start"] < (i["end"] or end)
                and i["start"] < end and (i["end"] is None or i["end"] > start)]
    points = {start} | {i["start"] for i in relevant if start < i["start"] < end}
    return max((sum(i["kg"] for i in relevant if i["start"] <= point
                    and (i["end"] is None or point < i["end"])) for point in points), default=0)


def construct(code, source, output):
    inventory = json.loads((source / "inventario.json").read_text(encoding="utf-8"))
    if inventory["commit"] != COMMIT:
        raise ValueError("El inventario no corresponde al commit de referencia.")
    for row in inventory["fuentes"]:
        content = (source / "fuentes" / row["archivo"]).read_bytes()
        if hashlib.sha256(content).hexdigest() != row["sha256"]:
            raise ValueError(f"Copia de fuente alterada: {row['archivo']}")
    additional = [
        "supabase/seed.sql",
        "supabase/migrations/20261021000000_food_hub_storage.sql",
        "supabase/migrations/20261030000000_matching_automation.sql",
        "scripts/import_pae_warehouses.py",
    ]
    sources = []
    contents = {}
    for name in additional:
        data = subprocess.run(["git", "-C", str(code), "show", f"{COMMIT}:{name}"],
                              check=True, capture_output=True).stdout
        path = output / "fuentes" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        if path.exists() and path.read_bytes() != data:
            raise ValueError(f"La fuente conservada difiere del commit: {name}")
        path.write_bytes(data)
        contents[name] = data.decode("utf-8")
        sources.append({"archivo": name, "sha256": hashlib.sha256(data).hexdigest()})

    def read_json(name):
        return json.loads((source / "fuentes" / name).read_text(encoding="utf-8"))

    now = datetime.fromisoformat(REFERENCE)
    start, end = datetime.fromisoformat(ARRIVAL), datetime.fromisoformat(DEPARTURE)
    delivery = now.date() + timedelta(days=4)
    if start.date() != delivery - timedelta(days=1) or end.date() != delivery:
        raise ValueError("La ventana no reproduce las fechas del demostrador.")
    if start.hour != 9 or end.hour != 9 or end - start != timedelta(hours=24):
        raise ValueError("La ventana no reproduce la configuración automática inicial.")
    automation = contents[additional[2]]
    for expression in ["arrival_hour integer not null default 9", "departure_hour integer not null default 9",
                       "d.delivery_date-1"]:
        if expression not in automation:
            raise ValueError("La configuración automática requiere revisión.")

    parcels = read_json("datasets/ciren/productores_ciren_rm_40.json")
    by_parcel = {row["objectid"]: row for row in parcels}
    seed = (source / "fuentes/scripts/seed-matching.mjs").read_text(encoding="utf-8")
    fruit_block = seed.split("const fruits = {", 1)[1].split("};", 1)[0]
    fruits = {key.strip("'"): value for key, value in re.findall(
        r"('[^']+'|[A-Z_]+):\s*'([^']+)'", fruit_block)}
    product_ids = {name: seeded_id("foodhubs-pilot-v1:", f"product:{species}")
                   for species, name in fruits.items()}
    tomato = re.search(r"\('([0-9a-f-]{36})', 'Tomate', 'kg'", contents["supabase/seed.sql"])
    if tomato is None:
        raise ValueError("No se encontró el identificador original del producto Tomate.")
    product_ids["Tomate"] = tomato.group(1)
    offers = []
    for row in inventory["ofertas_fruticolas_generadas"]:
        parcel = by_parcel[row["predio_objectid"]]
        pickup = {"id": seeded_id("foodhubs-pilot-v1:", f"parcel:{parcel['objectid']}"),
                  "name": f"Predio CIREN #{parcel['objectid']}", "commune": parcel["comuna"],
                  "latitude": parcel["lat"], "longitude": parcel["lon"], "species": parcel["especies"]}
        offers.append({"id": seeded_id("foodhubs-pilot-v1:", f"offer:{parcel['objectid']}"),
                       "productId": product_ids[row["producto"]], "productName": row["producto"],
                       "unit": "kg", "remainingQuantity": row["cantidad_sintetica"],
                       "price": row["precio_sintetico"], "availableFrom": str(now.date()),
                       "availableUntil": str(now.date() + timedelta(days=60)),
                       "createdAt": utc(now), "site": pickup, "synthetic": True})

    warehouses = {row["id_bodega"]: row for row in read_json("datasets/concessionaires/concesionarias_rm.json")}
    demands = []
    for case in inventory["demandas"]:
        row = warehouses[case["warehouse"]]
        site = {"id": str(uuid.uuid5(uuid.NAMESPACE_URL, "foodhubs:pae-rm:" + row["id_bodega"])),
                "name": row["nombre"], "commune": row["comuna"], "address": row["direccion"],
                "latitude": row["lat"], "longitude": row["lon"]}
        demands.append({"id": seeded_id("foodhubs:matching-demo-demands-v1:", case["key"]),
                        "deliveryDate": str(delivery), "createdAt": utc(now), "site": site,
                        "synthetic": True, "items": [
                            {"id": seeded_id("foodhubs:matching-demo-demands-v1:",
                                             f"{case['key']}:item:{item['product']}"),
                             "productId": product_ids[item["product"]], "productName": item["product"],
                             "unit": "kg", "remainingQuantity": item["quantity"]} for item in case["items"]]})

    # Intervalos reconstruidos del seed: recepción sin despacho ocupa indefinidamente;
    # la reserva vigente al cargar termina en asOf + 1 día. No se ejecuta SQL.
    occupied = {"start": now - timedelta(hours=3), "end": None, "kg": 300, "kind": "OCCUPIED"}
    reserved = {"start": now - timedelta(minutes=30), "end": now + timedelta(days=1),
                "kg": 200, "kind": "RESERVED"}
    hubs, capacities = [], []
    for index, row in enumerate(inventory["hubs"]):
        peak = peak_load([occupied, reserved] if index == 0 else [], start, end)
        hubs.append({"id": row["databaseId"], "name": row["name"], "commune": row["commune"],
                     "latitude": row["latitude"], "longitude": row["longitude"],
                     "availableKg": row["capacity_kg"] - peak})
        capacities.append({"hub_id": row["databaseId"], "capacidad_nominal_kg": row["capacity_kg"],
                           "carga_maxima_reconstruida_kg": peak, "disponible_kg": hubs[-1]["availableKg"]})
    snapshot = {"offers": offers, "demands": demands, "hubs": hubs}
    experiment = {"commit": COMMIT, "asOf": utc(now),
                  "window": {"arrivalAt": utc(start), "departureAt": utc(end)},
                  "snapshot": snapshot,
                  "cases": [{"key": c["key"], "name": c["name"], "warehouse": c["warehouse"],
                             "demandId": demand["id"], "expected": c["expected"]}
                            for c, demand in zip(inventory["demandas"], demands)],
                  "protocol": {
                      "estado": "Entradas preparadas; matching y grafos no ejecutados",
                      "referencia_local": REFERENCE, "ingreso_local": ARRIVAL, "salida_local": DEPARTURE,
                      "fuente_instante": "Inicio de la reejecución unitaria conservada; fija el reloj de carga hipotética",
                      "ventana": "Configuración automática inicial: día anterior 09:00 a entrega 09:00",
                      "tratamiento": "Demandas independientes sobre una misma instantánea sin confirmar propuestas",
                      "limite": "Los resultados de casos independientes no representan cumplimiento simultáneo de todas las demandas",
                      "distancias": "Pendiente de decisión del autor; no se selecciona proveedor en esta preparación",
                      "almacenamiento": "Reconstrucción documental de intervalos; no verifica funciones SQL",
                      "capacidad": capacities,
                      "ofertas_excluidas": "Ofertas iniciales de Papa: producto ausente de las cinco demandas",
                      "fuentes_adicionales": sources,
                  }}
    output.mkdir(parents=True, exist_ok=True)
    target = output / "entradas.json"
    target.write_text(json.dumps(experiment, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return experiment


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--codigo", type=Path, required=True)
    parser.add_argument("--fuentes", type=Path, required=True)
    parser.add_argument("--salida", type=Path, required=True)
    args = parser.parse_args()
    result = construct(args.codigo.resolve(), args.fuentes.resolve(), args.salida.resolve())
    print(json.dumps({"ofertas": len(result["snapshot"]["offers"]),
                      "demandas": len(result["cases"]), "ventana": result["window"],
                      "cupo_maipu_kg": result["snapshot"]["hubs"][0]["availableKg"],
                      "estado": result["protocol"]["estado"]}, ensure_ascii=False))
