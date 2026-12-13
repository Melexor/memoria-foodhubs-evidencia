import type { GeoPoint } from './types';

const EARTH_MEAN_RADIUS_METERS = 6_371_008.8;
const radians = (degrees: number) => (degrees * Math.PI) / 180;

export function assertGeoPoint(point: GeoPoint): void {
  if (
    !Number.isFinite(point.latitude) ||
    !Number.isFinite(point.longitude) ||
    Math.abs(point.latitude) > 90 ||
    Math.abs(point.longitude) > 180
  ) {
    throw new RangeError(
      'Coordenadas inválidas: se requieren latitud y longitud WGS 84.',
    );
  }
}

/** Pure Haversine distance in meters. No DB, network, clock or UI dependencies. */
export function straightLineDistanceMeters(
  from: GeoPoint,
  to: GeoPoint,
): number {
  assertGeoPoint(from);
  assertGeoPoint(to);
  const latitudeDelta = radians(to.latitude - from.latitude);
  const longitudeDelta = radians(to.longitude - from.longitude);
  const a =
    Math.sin(latitudeDelta / 2) ** 2 +
    Math.cos(radians(from.latitude)) *
      Math.cos(radians(to.latitude)) *
      Math.sin(longitudeDelta / 2) ** 2;

  // Clamp floating point error at coincident/antipodal points.
  return (
    2 *
    EARTH_MEAN_RADIUS_METERS *
    Math.asin(Math.sqrt(Math.min(1, Math.max(0, a))))
  );
}
