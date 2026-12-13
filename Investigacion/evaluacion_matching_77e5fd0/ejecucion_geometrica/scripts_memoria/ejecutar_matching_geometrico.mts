/** Ejecuta el servicio original con el proveedor geométrico original, sin servicios externos. */
import { readFileSync, writeFileSync, mkdirSync, existsSync } from 'node:fs';
import { resolve, dirname, relative, extname } from 'node:path';
import { pathToFileURL } from 'node:url';
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { parseArgs, isDeepStrictEqual } from 'node:util';

const COMMIT = '77e5fd0cbf6ab7c7b8de24cd2cd209af83b2736e';
const { values } = parseArgs({ options: {
  codigo: { type: 'string' }, entradas: { type: 'string' }, salida: { type: 'string' },
} });
if (!values.codigo || !values.entradas || !values.salida) {
  throw new Error('Indica --codigo, --entradas y --salida. Ejecutar mediante tsx con el tsconfig del proyecto.');
}
const code = resolve(values.codigo), output = resolve(values.salida);
const inputBytes = readFileSync(resolve(values.entradas));
const input = JSON.parse(inputBytes.toString('utf8'));
if (input.commit !== COMMIT) throw new Error('Las entradas corresponden a otra versión.');
const head = execFileSync('git', ['rev-parse', 'HEAD'], { cwd: code, encoding: 'utf8' }).trim();
if (head !== COMMIT) throw new Error('El checkout no está en el commit de referencia.');
const sha256 = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');
const manifest: { archivo: string; sha256: string; gitSha256: string; lineEndingsOnly: boolean }[] = [];
const visited = new Set<string>();
function preserve(name: string) {
  if (visited.has(name)) return;
  visited.add(name);
  const bytes = readFileSync(resolve(code, name));
  const original = execFileSync('git', ['show', `${COMMIT}:${name}`], { cwd: code });
  const lineEndingsOnly = !bytes.equals(original);
  if (bytes.toString('utf8').replaceAll('\r\n', '\n') !== original.toString('utf8').replaceAll('\r\n', '\n')) {
    throw new Error(`El contenido del archivo difiere del commit: ${name}`);
  }
  const target = resolve(output, 'fuentes_runtime', name);
  mkdirSync(dirname(target), { recursive: true });
  writeFileSync(target, bytes);
  const gitTarget = resolve(output, 'fuentes_git', name);
  mkdirSync(dirname(gitTarget), { recursive: true });
  writeFileSync(gitTarget, original);
  manifest.push({ archivo: name, sha256: sha256(bytes), gitSha256: sha256(original), lineEndingsOnly });
  if (extname(name) !== '.ts') return;
  for (const match of bytes.toString('utf8').matchAll(/from\s+['"]([^'"]+)['"]/g)) {
    const specifier = match[1];
    if (!specifier.startsWith('.') && !specifier.startsWith('@/')) continue;
    const base = specifier.startsWith('@/')
      ? resolve(code, 'src', specifier.slice(2)) : resolve(code, dirname(name), specifier);
    const candidates = [base, `${base}.ts`, `${base}.json`, resolve(base, 'index.ts')];
    const found = candidates.find(p => existsSync(p) && (extname(p) === '.ts' || extname(p) === '.json'));
    if (!found) throw new Error(`No se pudo conservar la dependencia ${specifier} de ${name}`);
    const rel = relative(code, found).replaceAll('\\', '/');
    if (rel.startsWith('../') || rel.startsWith('..\\')) throw new Error('Dependencia fuera del checkout.');
    preserve(rel);
  }
}
preserve('src/features/matching/service.ts');
preserve('src/lib/geo/straight-line-provider.ts');
preserve('package.json');
preserve('package-lock.json');
preserve('tsconfig.json');

// La evaluación no consulta OSRM, /api/routes ni una aplicación desplegada.
globalThis.fetch = async () => { throw new Error('HTTP deshabilitado en la evaluación geométrica.'); };
const serviceModule = await import(pathToFileURL(resolve(code, 'src/features/matching/service.ts')).href);
const providerModule = await import(pathToFileURL(resolve(code, 'src/lib/geo/straight-line-provider.ts')).href);
const calculateDemand = serviceModule.calculateDemand ?? serviceModule.default?.calculateDemand;
const straightLineProvider = providerModule.straightLineProvider ?? providerModule.default?.straightLineProvider;
if (!calculateDemand || !straightLineProvider) throw new Error('No se pudieron cargar los componentes originales.');

const startedAt = new Date().toISOString();
const results = [];
for (const scenario of input.cases) {
  const snapshot = structuredClone(input.snapshot);
  const before = JSON.stringify(snapshot);
  const result = await calculateDemand(snapshot, scenario.demandId, input.window, input.asOf, straightLineProvider);
  if (JSON.stringify(snapshot) !== before) throw new Error(`Se modificó la entrada de ${scenario.key}`);
  const sameInputReplay = await calculateDemand(structuredClone(input.snapshot), scenario.demandId,
    input.window, input.asOf, straightLineProvider);
  if (!isDeepStrictEqual(result.plan, sameInputReplay.plan)) {
    throw new Error(`La repetición con las mismas entradas cambia la salida de ${scenario.key}`);
  }
  for (const line of result.plan.lines) {
    if (!line.journey.legs.every((leg: any) => leg.mode === 'STRAIGHT_LINE'
      && leg.providerId === 'haversine-v1' && !leg.fallbackReason)) {
      throw new Error('La salida contiene un proveedor distinto al geométrico seleccionado.');
    }
  }
  const permuted = structuredClone(input.snapshot);
  permuted.offers.reverse();
  permuted.hubs.reverse();
  const permutedBefore = JSON.stringify(permuted);
  const replay = await calculateDemand(permuted, scenario.demandId, input.window, input.asOf, straightLineProvider);
  const permutedRowsFullPlanMatches = isDeepStrictEqual(result.plan, replay.plan);
  if (!permutedRowsFullPlanMatches) {
    writeFileSync(resolve(output, `discrepancia_permutacion_${scenario.key}.json`),
      JSON.stringify({ key: scenario.key, original: result.plan, permuted: replay.plan }, null, 2) + '\n', 'utf8');
  }
  // No se modifica el motor. Se comprueba y registra la diferencia encontrada:
  // el orden de la lista de ofertas excluidas puede seguir el orden de entrada.
  const normalizeExcludedOrder = (plan: any) => {
    const normalized = structuredClone(plan);
    for (const item of normalized.explanation ?? []) {
      item.excluded.sort((a: any, b: any) => a.offerId.localeCompare(b.offerId)
        || a.reason.localeCompare(b.reason));
    }
    return normalized;
  };
  if (!isDeepStrictEqual(normalizeExcludedOrder(result.plan), normalizeExcludedOrder(replay.plan))) {
    throw new Error(`La permutación cambia algo más que el orden de exclusiones de ${scenario.key}`);
  }
  if (JSON.stringify(permuted) !== permutedBefore) throw new Error('La repetición modificó su entrada.');
  const fixtureMatches = scenario.expected.every((expected: any) => {
    const coverage = result.plan.coverage.find((row: any) => row.productName === expected.product);
    return coverage && coverage.proposed === expected.proposed && coverage.shortage === expected.shortage;
  });
  if (!fixtureMatches) throw new Error(`La cobertura observada difiere del fixture: ${scenario.key}`);
  results.push({ key: scenario.key, name: scenario.name, warehouse: scenario.warehouse,
    demandId: scenario.demandId, expected: scenario.expected, fixtureMatches,
    repeatedSameInputMatches: true, permutedRowsFullPlanMatches,
    permutedRowsAssignmentsMatch: isDeepStrictEqual(result.plan.lines, replay.plan.lines),
    permutedRowsOnlyExcludedOrderDiffers: !permutedRowsFullPlanMatches,
    inputUnmodified: true, sameInputReplayPlan: sameInputReplay.plan,
    permutedRowsReplayPlan: replay.plan, ...result });
  console.log(JSON.stringify({ caso: scenario.key, asignaciones: result.plan.lines.length,
    cobertura: result.plan.coverage.map((r: any) => ({ producto: r.productName, solicitado: r.requested,
      asignado: r.proposed, faltante: r.shortage })) }));
}
const record = { commit: COMMIT, inputSha256: sha256(inputBytes), node: process.version,
  tsx: JSON.parse(readFileSync(resolve(code, 'node_modules/tsx/package.json'), 'utf8')).version,
  startedAt, finishedAt: new Date().toISOString(), provider: 'haversine-v1', mode: 'STRAIGHT_LINE',
  asOf: input.asOf, window: input.window, independentCases: true, externalHttpDisabled: true,
  sourceFiles: manifest, results,
  scope: 'Propuestas independientes, sin confirmación SQL. Las distancias son geométricas; no son recorridos viales ni viajes medidos.' };
mkdirSync(output, { recursive: true });
writeFileSync(resolve(output, 'resultados_matching.json'), JSON.stringify(record, null, 2) + '\n', 'utf8');
console.log(`Conservados ${results.length} casos, originales y reporte en ${output}`);
