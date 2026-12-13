import { computeMatching } from './engine';
import type { MatchingSnapshot, MatchingWindow } from './types';
import type { RouteProvider } from '@/lib/geo/types';

/** Shared by the automatic worker and manual action. Neither path reserves. */
export async function calculateDemand(snapshot: MatchingSnapshot, demandId: string, window: MatchingWindow, asOf: string, provider?: RouteProvider) {
  const input = { ...snapshot, demands: snapshot.demands.filter((demand) => demand.id === demandId) };
  if (input.demands.length !== 1) throw new Error('La demanda ya no está abierta. Actualiza la página.');
  if (!input.demands[0].items.length) throw new Error('La demanda no tiene productos para calcular.');
  return { snapshot: input, plan: await computeMatching(input, window, asOf, provider), window };
}
