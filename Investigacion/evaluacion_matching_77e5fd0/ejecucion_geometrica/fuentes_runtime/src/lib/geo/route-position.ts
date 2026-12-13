import { assertGeoPoint, straightLineDistanceMeters } from './distance';
import type { GeoPoint, RouteGeometry } from './types';

/** Illustrative progress along any polyline, not a measured GPS position. */
export function pointAlongGeometry(
  geometry: RouteGeometry,
  fraction: number,
): GeoPoint {
  if (!Number.isFinite(fraction) || fraction < 0 || fraction > 1) {
    throw new RangeError('El progreso debe estar entre 0 y 1.');
  }
  if (geometry.coordinates.length < 2)
    throw new RangeError('El trazado requiere al menos dos puntos.');

  const points = geometry.coordinates.map(([longitude, latitude]) => {
    const point = { latitude, longitude };
    assertGeoPoint(point);
    return point;
  });
  const lengths = points
    .slice(1)
    .map((point, index) => straightLineDistanceMeters(points[index], point));
  const total = lengths.reduce((sum, length) => sum + length, 0);
  if (total === 0 || fraction === 0) return points[0];
  if (fraction === 1) return points[points.length - 1];

  let remaining = total * fraction;
  for (let index = 0; index < lengths.length; index++) {
    const length = lengths[index];
    if (length === 0) continue;
    if (remaining <= length) {
      const start = points[index];
      const end = points[index + 1];
      const ratio = remaining / length;
      const longitudeDelta =
        ((end.longitude - start.longitude + 540) % 360) - 180;
      return {
        latitude: start.latitude + (end.latitude - start.latitude) * ratio,
        longitude:
          ((start.longitude + longitudeDelta * ratio + 540) % 360) - 180,
      };
    }
    remaining -= length;
  }
  return points[points.length - 1];
}
