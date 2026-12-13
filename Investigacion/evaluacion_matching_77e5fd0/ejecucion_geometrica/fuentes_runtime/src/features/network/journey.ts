import { routeProvider } from '@/lib/geo/provider';
import { pointAlongGeometry } from '@/lib/geo/route-position';
import type { GeoPoint, Route, RouteProvider } from '@/lib/geo/types';

export type Journey = { legs: [Route, Route]; distanceMeters: number };

export async function routeViaHub(
  pickup: GeoPoint,
  hub: GeoPoint,
  delivery: GeoPoint,
  provider: RouteProvider = routeProvider,
): Promise<Journey> {
  const legs = await Promise.all([
    provider.getRoute(pickup, hub),
    provider.getRoute(hub, delivery),
  ]);
  return {
    legs,
    distanceMeters: legs[0].distanceMeters + legs[1].distanceMeters,
  };
}

export const journeyStages = [
  { id: 'PLANNED', label: 'Por retirar' },
  { id: 'TO_HUB', label: 'En camino al hub' },
  { id: 'AT_HUB', label: 'En el Food Hub' },
  { id: 'TO_DESTINATION', label: 'En camino al destino' },
  { id: 'DELIVERED', label: 'Entregado' },
] as const;

export type JourneyStage = (typeof journeyStages)[number]['id'];

export function journeyPosition(
  journey: Journey,
  stage: JourneyStage,
): GeoPoint {
  switch (stage) {
    case 'PLANNED':
      return pointAlongGeometry(journey.legs[0].geometry, 0);
    case 'TO_HUB':
      return pointAlongGeometry(journey.legs[0].geometry, 0.5);
    case 'AT_HUB':
      return pointAlongGeometry(journey.legs[0].geometry, 1);
    case 'TO_DESTINATION':
      return pointAlongGeometry(journey.legs[1].geometry, 0.5);
    case 'DELIVERED':
      return pointAlongGeometry(journey.legs[1].geometry, 1);
  }
}
