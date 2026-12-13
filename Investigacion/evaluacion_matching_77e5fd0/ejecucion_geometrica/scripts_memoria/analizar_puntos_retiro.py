"""Verifica propuestas calculadas y construye grafos dirigidos de flujo por producto."""

import argparse
from collections import defaultdict
import csv
from datetime import datetime
from decimal import Decimal
import hashlib
import json
from pathlib import Path


def hundredths(value):
    quantity = Decimal(str(value)) * 100
    if quantity != quantity.to_integral_value():
        raise ValueError(f"Cantidad fuera de la precisión de centésimas: {value}")
    return int(quantity)


def graph(nodes, flows, product_names):
    edges = []
    for (origin, destination), quantities in sorted(flows.items()):
        edges.append({"source": origin, "target": destination,
                      "products": [{"productId": product, "productName": product_names[product],
                                    "quantityHundredthsKg": quantity, "quantityKg": quantity / 100}
                                   for product, quantity in sorted(quantities.items())]})
    return {"directed": True, "weightUnit": "kg por producto", "nodes": nodes, "edges": edges}


def analyze(input_path, result_path, output):
    input_bytes, result_bytes = input_path.read_bytes(), result_path.read_bytes()
    inputs, run = json.loads(input_bytes), json.loads(result_bytes)
    if run["inputSha256"] != hashlib.sha256(input_bytes).hexdigest():
        raise ValueError("El reporte no corresponde a las entradas conservadas.")
    if run["commit"] != inputs["commit"] or run["provider"] != "haversine-v1":
        raise ValueError("Versión o proveedor inesperados.")
    if run["mode"] != "STRAIGHT_LINE" or not run["externalHttpDisabled"]:
        raise ValueError("El reporte no corresponde a la evaluación geométrica aislada.")
    source_snapshot = inputs["snapshot"]
    offers = {o["id"]: o for o in source_snapshot["offers"]}
    hubs = {h["id"]: h for h in source_snapshot["hubs"]}
    demands = {d["id"]: d for d in source_snapshot["demands"]}
    if len(run["results"]) != len(inputs["cases"]):
        raise ValueError("Faltan casos en los resultados.")
    definitions = {c["key"]: c for c in inputs["cases"]}
    if {c["key"] for c in run["results"]} != set(definitions):
        raise ValueError("Los identificadores de caso no coinciden con las entradas.")
    reference = datetime.fromisoformat(inputs["asOf"])
    local_zone = datetime.fromisoformat(inputs["protocol"]["referencia_local"]).tzinfo
    arrival_day = datetime.fromisoformat(inputs["window"]["arrivalAt"]).astimezone(local_zone).date().isoformat()
    summaries, coverage_rows, graph_records = [], [], []
    for case in run["results"]:
        if case["demandId"] != definitions[case["key"]]["demandId"]:
            raise ValueError("El caso se calculó para otra demanda.")
        demand = demands[case["demandId"]]
        items = {i["id"]: i for i in demand["items"]}
        plan = case["plan"]
        if plan["asOf"] != inputs["asOf"] or plan["window"] != inputs["window"]:
            raise ValueError("El plan cambió el reloj o la ventana.")
        by_offer, by_hub, by_item = defaultdict(int), defaultdict(int), defaultdict(int)
        origin_product, hub_in, hub_out = defaultdict(int), defaultdict(int), defaultdict(int)
        direct, via = defaultdict(lambda: defaultdict(int)), defaultdict(lambda: defaultdict(int))
        product_names, pickups, used_hubs = {}, {}, {}
        destination = "B:" + demand["site"]["id"]
        for line in plan["lines"]:
            offer, item = offers[line["offerId"]], items[line["demandItemId"]]
            hub = hubs[line["hub"]["id"]]
            quantity = hundredths(line["quantity"])
            if quantity <= 0 or line["demandId"] != demand["id"]:
                raise ValueError("Cantidad o demanda de asignación no válida.")
            if offer["productId"] != item["productId"] or line["productId"] != item["productId"]:
                raise ValueError("La asignación mezcla productos distintos.")
            if offer["unit"] != "kg" or item["unit"] != "kg":
                raise ValueError("La evaluación espera cantidades en kg.")
            if datetime.fromisoformat(offer["createdAt"]) > reference:
                raise ValueError("La oferta no existía en el instante de referencia.")
            if not offer["availableFrom"] <= arrival_day <= offer["availableUntil"]:
                raise ValueError("La oferta no estaba disponible en el día de ingreso.")
            if line["pickup"]["id"] != offer["site"]["id"] or line["delivery"]["id"] != demand["site"]["id"]:
                raise ValueError("El origen o destino difiere de la entrada.")
            if not all(leg["mode"] == "STRAIGHT_LINE" and leg["providerId"] == "haversine-v1"
                       for leg in line["journey"]["legs"]):
                raise ValueError("Una asignación no utilizó el proveedor esperado.")
            product = line["productId"]
            product_names[product] = item["productName"]
            pickup_key, hub_key = "P:" + offer["site"]["id"], "H:" + hub["id"]
            pickups[pickup_key], used_hubs[hub_key] = line["pickup"], line["hub"]
            by_offer[offer["id"]] += quantity
            by_hub[hub["id"]] += quantity
            by_item[item["id"]] += quantity
            origin_product[(pickup_key, product)] += quantity
            hub_in[(hub_key, product)] += quantity
            hub_out[(hub_key, product)] += quantity
            direct[(pickup_key, destination)][product] += quantity
            via[(pickup_key, hub_key)][product] += quantity
            via[(hub_key, destination)][product] += quantity

        if any(q > hundredths(offers[k]["remainingQuantity"]) for k, q in by_offer.items()):
            raise ValueError("La propuesta excede un saldo de oferta.")
        if any(q > hundredths(hubs[k]["availableKg"]) for k, q in by_hub.items()):
            raise ValueError("La propuesta excede el cupo recibido de un hub.")
        coverage = {r["demandItemId"]: r for r in plan["coverage"]}
        if set(coverage) != set(items):
            raise ValueError("La cobertura no corresponde a los ítems de demanda.")
        for item_id, item in items.items():
            proposed, requested = by_item[item_id], hundredths(item["remainingQuantity"])
            recorded = coverage[item_id]
            if not 0 <= proposed <= requested:
                raise ValueError("La asignación excede la cantidad pendiente de un ítem.")
            if hundredths(recorded["proposed"]) != proposed or hundredths(recorded["requested"]) != requested:
                raise ValueError("Las líneas no coinciden con la cobertura informada.")
            if hundredths(recorded["shortage"]) != requested - proposed:
                raise ValueError("El faltante no conserva las cantidades del ítem.")
            coverage_rows.append({"caso": case["key"], "producto": item["productName"],
                                  "solicitado_kg": requested / 100, "asignado_kg": proposed / 100,
                                  "faltante_kg": (requested - proposed) / 100,
                                  "cobertura_porcentaje": 100 * proposed / requested if requested else None})

        # Contraste de conservación en los grafos ya agregados, independiente de las listas auxiliares.
        for (pickup, product), quantity in origin_product.items():
            outgoing = sum(products.get(product, 0) for (a, _), products in via.items() if a == pickup)
            if direct[(pickup, destination)][product] != quantity or outgoing != quantity:
                raise ValueError("Los escenarios no conservan el mismo flujo por origen y producto.")
        for hub_key in used_hubs:
            for product in product_names:
                incoming = sum(products.get(product, 0) for (_, b), products in via.items() if b == hub_key)
                outgoing = sum(products.get(product, 0) for (a, _), products in via.items() if a == hub_key)
                if incoming != outgoing:
                    raise ValueError("Un hub no conserva el flujo de un producto.")
        for product in product_names:
            incoming_direct = sum(products.get(product, 0) for (_, b), products in direct.items() if b == destination)
            incoming_via = sum(products.get(product, 0) for (_, b), products in via.items() if b == destination)
            if incoming_direct != incoming_via:
                raise ValueError("La bodega recibe cantidades distintas entre escenarios.")

        active = bool(plan["lines"])
        p_nodes = [{"id": k, "role": "P", "siteId": v["id"], "name": v["name"]}
                   for k, v in sorted(pickups.items())]
        h_nodes = [{"id": k, "role": "H", "siteId": v["id"], "name": v["name"]}
                   for k, v in sorted(used_hubs.items())]
        b_nodes = [{"id": destination, "role": "B", "siteId": demand["site"]["id"],
                    "name": demand["site"]["name"]}] if active else []
        original_graph = graph(p_nodes + b_nodes, direct, product_names)
        consolidated_graph = graph(p_nodes + h_nodes + b_nodes, via, product_names)
        # Conteo a partir de la topología agregada y verificación contra las líneas.
        n0 = len({e["source"] for e in original_graph["edges"] if e["target"] == destination})
        nh = len({e["source"] for e in consolidated_graph["edges"] if e["target"] == destination})
        if n0 != len(pickups) or nh != len(used_hubs):
            raise ValueError("La topología no reproduce los puntos de retiro de las asignaciones.")
        summary = {"caso": case["key"], "bodega": case["warehouse"],
                   "asignado_kg": sum(by_item.values()) / 100,
                   "predios_origen": n0, "hubs_utilizados": nh,
                   "diferencia_puntos": n0 - nh if active else None,
                   "comparacion_aplicable": active,
                   "conservacion_por_producto": True,
                   "saldos_y_cupos_respetados": True,
                   "repeticion_misma_entrada_identica": case["repeatedSameInputMatches"],
                   "asignaciones_identicas_al_permutar": case["permutedRowsAssignmentsMatch"],
                   "plan_completo_identico_al_permutar": case["permutedRowsFullPlanMatches"],
                   "solo_orden_exclusiones_difiere": case["permutedRowsOnlyExcludedOrderDiffers"]}
        summaries.append(summary)
        graph_records.append({"caso": case["key"], "sin_hubs": original_graph,
                              "con_hubs": consolidated_graph, "indicadores": summary})

    output.mkdir(parents=True, exist_ok=True)
    for filename, rows in [("cobertura_por_producto.csv", coverage_rows), ("puntos_retiro.csv", summaries)]:
        with (output / filename).open("w", encoding="utf-8", newline="") as handle:
            writer = csv.DictWriter(handle, fieldnames=list(rows[0]))
            writer.writeheader()
            writer.writerows(rows)
    report = {"commit": run["commit"], "provider": run["provider"], "window": run["window"],
              "inputSha256": hashlib.sha256(input_bytes).hexdigest(),
              "matchingReportSha256": hashlib.sha256(result_bytes).hexdigest(),
              "casos": graph_records,
              "limites": ["Casos independientes: no se suman como atención simultánea",
                          "Comparación condicionada a las asignaciones seleccionadas",
                          "Puntos distintos de retiro: no equivale a visitas o viajes",
                          "Distancias geométricas: no se ejecutaron rutas viales",
                          "Cupos reconstruidos: no se ejecutó la confirmación SQL"]}
    (output / "grafos_y_verificacion.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return summaries


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--entradas", type=Path, required=True)
    parser.add_argument("--matching", type=Path, required=True)
    parser.add_argument("--salida", type=Path, required=True)
    args = parser.parse_args()
    rows = analyze(args.entradas, args.matching, args.salida)
    print(json.dumps(rows, ensure_ascii=False))
