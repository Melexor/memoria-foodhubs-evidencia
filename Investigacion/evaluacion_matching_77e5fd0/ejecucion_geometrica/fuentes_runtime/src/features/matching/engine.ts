import { routeProvider } from '@/lib/geo/provider';
import { assertGeoPoint } from '@/lib/geo/distance';
import type { RouteProvider } from '@/lib/geo/types';
import { routeViaHub } from '@/features/network/journey';
import type {
  MatchingCoverage, MatchingLine, MatchingPlan, MatchingSnapshot, MatchingWindow, MatchingExplanationItem,
} from './types';

export const MATCHING_POLICY = 'distance-capacity-kg-v1';
export const MAX_STORAGE_HOURS = 72;

export function chileanDate(instant: string): string {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Santiago', year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(new Date(instant));
  const part = (name: string) => parts.find((value) => value.type === name)!.value;
  return `${part('year')}-${part('month')}-${part('day')}`;
}

export function validateWindow(window: MatchingWindow, asOf: string) {
  const start = Date.parse(window.arrivalAt);
  const end = Date.parse(window.departureAt);
  const now = Date.parse(asOf);
  if (![start, end, now].every(Number.isFinite) || start <= now || end <= start ||
    end - start > MAX_STORAGE_HOURS * 3600000) {
    throw new Error('Usa una ventana futura de almacenamiento de hasta 72 horas.');
  }
}

// Quantities use integer hundredths. No kg/unit/box conversions are implicit.
function hundredths(value: number): number {
  const scaled = Math.round(value * 100);
  if (!Number.isFinite(value) || value < 0 || !Number.isSafeInteger(scaled) ||
    Math.abs(value * 100 - scaled) > 0.0001) throw new Error('Cantidad o precio inválido.');
  return scaled;
}

/** Deterministic greedy proposal. No DB writes, implicit clock or stock reservations. */
export async function computeMatching(
  snapshot: MatchingSnapshot,
  window: MatchingWindow,
  asOf: string,
  provider: RouteProvider = routeProvider,
): Promise<MatchingPlan> {
  validateWindow(window, asOf);
  const arrivalDay = chileanDate(window.arrivalAt);
  const deliveryDay = chileanDate(window.departureAt);
  const offers = snapshot.offers.filter((offer) => Date.parse(offer.createdAt) <= Date.parse(asOf));
  const balance = new Map(offers.map((offer) => [offer.id, hundredths(offer.remainingQuantity)]));
  const hubBalance = new Map(snapshot.hubs.map((hub) => [hub.id, hundredths(hub.availableKg)]));
  for (const list of [snapshot.offers, snapshot.demands, snapshot.hubs]) {
    if (new Set(list.map((row) => row.id)).size !== list.length) throw new Error('Identificadores duplicados.');
  }
  const lines: MatchingLine[] = [];
  const coverage: MatchingCoverage[] = [];
  const explanation: MatchingExplanationItem[] = [];
  const routeCache = new Map<string, ReturnType<typeof routeViaHub>>();
  const demands = [...snapshot.demands].filter((demand) => Date.parse(demand.createdAt) <= Date.parse(asOf))
    .sort((a, b) => a.deliveryDate.localeCompare(b.deliveryDate) ||
      Date.parse(a.createdAt) - Date.parse(b.createdAt) || a.id.localeCompare(b.id));

  for (const demand of demands) {
    for (const item of [...demand.items].sort((a, b) => a.id.localeCompare(b.id))) {
      const requested = hundredths(item.remainingQuantity);
      const trace: MatchingExplanationItem = { demandItemId: item.id, productName: item.productName, requested: requested / 100, excluded: [], candidates: [], decisions: [] };
      explanation.push(trace);
      for (const offer of offers) {
        const reason = offer.productId !== item.productId ? 'Producto distinto' : offer.unit !== 'kg' ? 'Unidad no soportada' :
          offer.availableFrom > arrivalDay || offer.availableUntil < arrivalDay ? 'Fuera de disponibilidad al ingreso' :
            !offer.site ? 'Sin predio vinculado' : !balance.get(offer.id) ? 'Sin saldo disponible' : null;
        if (reason) trace.excluded.push({ offerId: offer.id, reason });
      }
      let pending = requested;
      const diagnostics = new Set<string>();
      if (item.unit !== 'kg') diagnostics.add('Unidad no soportada: esta política sólo asigna kilos.');
      if (!demand.site) diagnostics.add('La demanda no tiene bodega vinculada.');
      if (demand.deliveryDate !== deliveryDay) diagnostics.add('La salida del hub debe coincidir con el día de entrega en Santiago.');
      const eligible = offers.filter((offer) => offer.productId === item.productId && offer.unit === 'kg' &&
        offer.availableFrom <= arrivalDay && offer.availableUntil >= arrivalDay);
      if (!eligible.length) diagnostics.add('No hay ofertas del producto disponibles el día de ingreso.');
      if (eligible.some((offer) => !offer.site)) diagnostics.add('Hay ofertas sin predio vinculado; se excluyeron.');
      const candidates: { offer: typeof offers[number]; hub: MatchingSnapshot['hubs'][number]; journey: MatchingLine['journey'] }[] = [];
      let routeAttempts = 0;
      let routeFailures = 0;
      if (item.unit === 'kg' && demand.site && demand.deliveryDate === deliveryDay) {
        assertGeoPoint(demand.site);
        for (const offer of eligible.filter((value) => value.site && balance.get(value.id)! > 0)) {
          hundredths(offer.price);
          assertGeoPoint(offer.site!);
          for (const hub of snapshot.hubs) {
            if (!hubBalance.get(hub.id)) continue;
            assertGeoPoint(hub);
            const key = JSON.stringify([offer.id, hub.id, demand.site.id]);
            let route = routeCache.get(key);
            if (!route) {
              route = routeViaHub(offer.site!, hub, demand.site, provider);
              routeCache.set(key, route);
            }
            try {
              routeAttempts++;
              const journey = await route;
              if (journey.legs.some((leg) => leg.mode === 'STRAIGHT_LINE')) diagnostics.add('Hay tramos aproximados en línea recta porque no se obtuvo una ruta vial.');
              if (!Number.isFinite(journey.distanceMeters) || journey.distanceMeters < 0)
                throw new Error('Invalid route');
              candidates.push({ offer, hub, journey });
            } catch {
              routeFailures++;
              diagnostics.add('Algunas rutas no se pudieron calcular y fueron excluidas.');
            }
          }
        }
      }
      if (routeAttempts > 0 && routeFailures === routeAttempts) throw new Error('No se pudieron obtener rutas viales para esta demanda. Comprueba el servicio y los accesos; intenta nuevamente.');
      candidates.sort((a, b) => a.journey.distanceMeters - b.journey.distanceMeters ||
        a.offer.price - b.offer.price || a.offer.availableUntil.localeCompare(b.offer.availableUntil) ||
        a.offer.id.localeCompare(b.offer.id) || a.hub.id.localeCompare(b.hub.id));
      trace.candidates = candidates.map(({ offer, hub, journey }) => ({ offerId: offer.id, pickup: offer.site!.name,
        hub: hub.name, distanceMeters: journey.distanceMeters, price: offer.price,
        offerBalance: balance.get(offer.id)! / 100, hubBalance: hubBalance.get(hub.id)! / 100 }));

      while (pending > 0) {
        const usable = candidates.filter(({ offer, hub }) => balance.get(offer.id)! > 0 && hubBalance.get(hub.id)! > 0);
        // First retry farther hubs for the entire proposed lot. Only if none fit,
        // split across hubs rather than discard physically usable capacity.
        const selected = usable.find(({ offer, hub }) => hubBalance.get(hub.id)! >= Math.min(pending, balance.get(offer.id)!)) ?? usable[0];
        if (!selected) break;
        const { offer, hub, journey } = selected;
        const desired = Math.min(pending, balance.get(offer.id)!);
        const amount = Math.min(desired, hubBalance.get(hub.id)!);
        const skippedHubs = usable.filter((candidate) => candidate.offer.id === offer.id &&
          candidate.journey.distanceMeters < journey.distanceMeters && hubBalance.get(candidate.hub.id)! < desired)
          .map((candidate) => candidate.hub.name);
        const costCents = Number((BigInt(amount) * BigInt(hundredths(offer.price)) + 50n) / 100n);
        if (!Number.isSafeInteger(costCents)) throw new Error('Costo fuera de rango.');
        const productCost = costCents / 100;
        lines.push({ demandId: demand.id, demandItemId: item.id, offerId: offer.id,
          productId: item.productId, productName: item.productName, quantity: amount / 100,
          unitPrice: offer.price, productCost, pickup: offer.site!, delivery: demand.site!,
          hub, journey, skippedHubs });
        balance.set(offer.id, balance.get(offer.id)! - amount);
        hubBalance.set(hub.id, hubBalance.get(hub.id)! - amount);
        trace.decisions.push({ pickup: offer.site!.name, hub: hub.name, quantity: amount / 100,
          pendingBefore: pending / 100, pendingAfter: (pending - amount) / 100,
          offerAfter: balance.get(offer.id)! / 100, hubAfter: hubBalance.get(hub.id)! / 100,
          reason: skippedHubs.length ? 'Se eligió un hub con cupo para el lote completo; los más cercanos no tenían capacidad suficiente.' :
            amount < desired ? 'Ningún hub admite el lote completo; se reparte usando la capacidad disponible.' : 'Primer candidato ordenado por recorrido, precio, fin de disponibilidad e identificadores con cupo para el lote.' });
        pending -= amount;
      }
      if (pending && candidates.length) {
        diagnostics.add('Stock disponible o capacidad de almacenamiento insuficiente para cubrir el saldo.');
      } else if (pending && eligible.length && !diagnostics.size) {
        diagnostics.add('No quedan ofertas con saldo y hubs con capacidad.');
      }
      coverage.push({ demandId: demand.id, demandItemId: item.id,
        productName: item.productName, unit: item.unit, requested: requested / 100,
        proposed: (requested - pending) / 100, shortage: pending / 100,
        status: pending === 0 ? 'COVERED' : pending === requested ? 'UNCOVERED' : 'PARTIAL',
        diagnostics: [...diagnostics] });
    }
  }
  const costCents = lines.reduce((sum, line) => sum + Math.round(line.productCost * 100), 0);
  if (!Number.isSafeInteger(costCents)) throw new Error('Costo total fuera de rango.');
  return { policy: MATCHING_POLICY, asOf, window, lines, coverage, productCost: costCents / 100, explanation };
}
