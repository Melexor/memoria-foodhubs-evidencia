/** Mide el servicio original con entradas y proveedor geométrico fijos. */
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { parseArgs, isDeepStrictEqual } from 'node:util';
import { createHash } from 'node:crypto';
import { performance } from 'node:perf_hooks';
import os from 'node:os';

const { values } = parseArgs({ options: {
  codigo: { type: 'string' }, entradas: { type: 'string' }, referencia: { type: 'string' },
  salida: { type: 'string' }, previas: { type: 'string', default: '10' },
  muestras: { type: 'string', default: '100' },
} });
if (!values.codigo || !values.entradas || !values.referencia || !values.salida) {
  throw new Error('Indica --codigo, --entradas, --referencia y --salida.');
}
const warmups = Number(values.previas), repetitions = Number(values.muestras);
if (!Number.isSafeInteger(warmups) || warmups < 0 || !Number.isSafeInteger(repetitions) || repetitions < 1) {
  throw new Error('Las cantidades de ejecuciones deben ser enteros válidos.');
}
const code = resolve(values.codigo), output = resolve(values.salida);
const inputBytes = readFileSync(resolve(values.entradas));
const referenceBytes = readFileSync(resolve(values.referencia));
const input = JSON.parse(inputBytes.toString('utf8'));
const reference = JSON.parse(referenceBytes.toString('utf8'));
const sha256 = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');
if (input.commit !== reference.commit || sha256(inputBytes) !== reference.inputSha256) {
  throw new Error('La referencia y las entradas no corresponden a la misma ejecución.');
}
for (const row of reference.sourceFiles) {
  if (sha256(readFileSync(resolve(code, row.archivo))) !== row.sha256) {
    throw new Error(`La fuente no coincide con la copia verificada: ${row.archivo}`);
  }
}
globalThis.fetch = async () => { throw new Error('HTTP deshabilitado durante la medición geométrica.'); };
const serviceModule = await import(pathToFileURL(resolve(code, 'src/features/matching/service.ts')).href);
const providerModule = await import(pathToFileURL(resolve(code, 'src/lib/geo/straight-line-provider.ts')).href);
const calculateDemand = serviceModule.calculateDemand ?? serviceModule.default?.calculateDemand;
const provider = providerModule.straightLineProvider ?? providerModule.default?.straightLineProvider;
if (!calculateDemand || !provider) throw new Error('No se cargaron los componentes originales.');

const cases = input.cases.map((definition: any) => {
  const baseline = reference.results.find((row: any) => row.key === definition.key);
  if (!baseline || baseline.demandId !== definition.demandId) throw new Error('Caso sin referencia válida.');
  return { ...definition, baseline: baseline.plan };
});
const observations: { caso: string; ronda: number; posicion: number; duracion_ms: number }[] = [];
async function calculate(scenario: any, measured: boolean, round: number, position: number) {
  // Preparación y comprobaciones fuera del intervalo medido.
  const snapshot = structuredClone(input.snapshot);
  const before = JSON.stringify(snapshot);
  const start = performance.now();
  const result = await calculateDemand(snapshot, scenario.demandId, input.window, input.asOf, provider);
  const elapsed = performance.now() - start;
  if (!isDeepStrictEqual(result.plan, scenario.baseline) || JSON.stringify(snapshot) !== before) {
    throw new Error(`Se alteró la salida o la entrada de ${scenario.key}`);
  }
  if (measured) observations.push({ caso: scenario.key, ronda: round + 1, posicion: position + 1, duracion_ms: elapsed });
}
const startedAt = new Date().toISOString();
for (let round = 0; round < warmups; round++) {
  for (let position = 0; position < cases.length; position++) {
    await calculate(cases[(position + round) % cases.length], false, round, position);
  }
}
const measuredStartedAt = new Date().toISOString();
for (let round = 0; round < repetitions; round++) {
  for (let position = 0; position < cases.length; position++) {
    await calculate(cases[(position + round) % cases.length], true, round, position);
  }
}
mkdirSync(output, { recursive: true });
const metadata = {
  commit: input.commit, provider: 'haversine-v1', mode: 'STRAIGHT_LINE', node: process.version,
  tsx: JSON.parse(readFileSync(resolve(code, 'node_modules/tsx/package.json'), 'utf8')).version,
  startedAt, measuredStartedAt, finishedAt: new Date().toISOString(),
  inputSha256: sha256(inputBytes), referenceSha256: sha256(referenceBytes),
  warmupsPerCase: warmups, repetitionsPerCase: repetitions, observationCount: observations.length,
  order: 'Rotación de la primera posición por ronda; cinco casos secuenciales por ronda',
  clock: 'performance.now; tiempo transcurrido alrededor de await calculateDemand',
  included: ['Selección de demanda en el servicio', 'Motor y explicación', 'Proveedor geométrico y construcción de recorridos'],
  excluded: ['Importación de módulos', 'Clonación de la entrada', 'Comprobación de salida', 'Escritura de resultados',
    'Lectura SQL', 'HTTP y rutas viales', 'Confirmación de reservas', 'Interfaz y autenticación'],
  externalHttpDisabled: true, outputMatchesBaseline: true, inputUnmodified: true,
  environment: { platform: os.platform(), release: os.release(), architecture: os.arch(),
    cpuModel: os.cpus()[0]?.model, logicalCpus: os.cpus().length, totalMemoryBytes: os.totalmem(),
    otherProcessLoadControlled: false, cpuAffinityFixed: false },
  cases: cases.map((scenario: any) => {
    const demand = input.snapshot.demands.find((d: any) => d.id === scenario.demandId);
    return { key: scenario.key, demandId: scenario.demandId, items: demand.items.length,
      offersInSnapshot: input.snapshot.offers.length, hubs: input.snapshot.hubs.length,
      demandsInSnapshot: input.snapshot.demands.length,
      candidateCombinations: scenario.baseline.explanation.reduce((sum: number, item: any) => sum + item.candidates.length, 0),
      assignedLines: scenario.baseline.lines.length };
  }),
  sourceFiles: reference.sourceFiles, observations,
};
writeFileSync(resolve(output, 'mediciones.json'), JSON.stringify(metadata, null, 2) + '\n', 'utf8');
const csv = ['caso,ronda,posicion,duracion_ms', ...observations.map(r => `${r.caso},${r.ronda},${r.posicion},${r.duracion_ms}`)].join('\n') + '\n';
writeFileSync(resolve(output, 'mediciones.csv'), csv, 'utf8');
console.log(JSON.stringify({ observaciones: observations.length, casos: cases.length,
  previasPorCaso: warmups, muestrasPorCaso: repetitions, entorno: metadata.environment,
  coincidenciaConReferencia: true }));
