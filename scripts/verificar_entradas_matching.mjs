// Comprueba entradas reconstruidas contra funciones originales y reglas básicas.
// No ejecuta el motor de matching, consultas de rutas ni SQL.
import { readFileSync, writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { createHash } from 'node:crypto';
import assert from 'node:assert/strict';

const base = resolve('Investigacion/evaluacion_matching_77e5fd0');
const source = resolve('Investigacion/escenario_matching_77e5fd0/fuentes');
const raw = readFileSync(resolve(base, 'entradas.json'));
const data = JSON.parse(raw.toString('utf8'));
const { demoDemandId } = await import(pathToFileURL(resolve(source, 'scripts/lib/demo-demand-id.mjs')).href);
const { pilotProducer } = await import(pathToFileURL(resolve(source, 'scripts/lib/pilot-producer.mjs')).href);
const parcels = JSON.parse(readFileSync(resolve(source, 'datasets/ciren/productores_ciren_rm_40.json'), 'utf8'));
const linked = parcels.filter(row => pilotProducer(row.comuna));
assert.equal(linked.length, data.snapshot.offers.length);
for (const c of data.cases) {
  assert.equal(c.demandId, demoDemandId(c.key));
  const d = data.snapshot.demands.find(d => d.id === c.demandId);
  assert.ok(d);
  for (const i of d.items) assert.equal(i.id, demoDemandId(`${c.key}:item:${i.productName}`));
}
for (const site of [...data.snapshot.hubs, ...data.snapshot.offers.map(o => o.site), ...data.snapshot.demands.map(d => d.site)]) {
  assert.ok(Number.isFinite(site.latitude) && site.latitude >= -90 && site.latitude <= 90);
  assert.ok(Number.isFinite(site.longitude) && site.longitude >= -180 && site.longitude <= 180);
}
assert.equal(new Set(data.snapshot.offers.map(o => o.id)).size, 6);
assert.equal(new Set(data.snapshot.hubs.map(h => h.id)).size, 10);
assert.equal(new Set(data.snapshot.demands.map(d => d.id)).size, 5);
assert.ok(data.snapshot.offers.every(o => o.unit === 'kg' && o.remainingQuantity > 0 && o.price >= 0));
const start = Date.parse(data.window.arrivalAt), end = Date.parse(data.window.departureAt);
assert.ok(start > Date.parse(data.asOf));
assert.equal((end - start) / 3600000, 24);
assert.ok(data.snapshot.hubs.every(h => h.availableKg >= 0));
const q = Object.fromEntries(data.protocol.capacidad.map(h => [h.hub_id, h]));
for (const h of data.snapshot.hubs) {
  assert.equal(h.availableKg, q[h.id].capacidad_nominal_kg - q[h.id].carga_maxima_reconstruida_kg);
}
const totals = {};
for (const offer of data.snapshot.offers) totals[offer.productName] = (totals[offer.productName] ?? 0) + offer.remainingQuantity;
const report = {
  commit: data.commit,
  entradas_sha256: createHash('sha256').update(raw).digest('hex'),
  estado: 'PASS',
  comprobaciones: [
    'vinculos de productor contra funcion original', 'IDs de demandas e items contra funcion original',
    'coordenadas finitas dentro de rango', 'identificadores unicos',
    'cantidades positivas y unidad kg', 'ventana futura de 24 horas',
    'cupos no negativos y consistentes con reconstruccion',
  ],
  inventario: { ofertas: 6, demandas: 5, hubs: 10 },
  oferta_sintetica_por_producto_kg: totals,
  limite: 'Comprueba preparacion de entradas; no ejecuta matching, grafos, consultas de rutas ni funciones SQL.',
};
writeFileSync(resolve(base, 'verificacion_entradas.json'), JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report));
