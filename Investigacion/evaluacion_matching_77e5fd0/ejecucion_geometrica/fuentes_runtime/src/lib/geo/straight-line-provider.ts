import { straightLineDistanceMeters } from './distance';
import type { RouteProvider } from './types';

export const straightLineProvider: RouteProvider = {
  async getRoute(from, to) {
    return {
      distanceMeters: straightLineDistanceMeters(from, to),
      geometry: {
        type: 'LineString',
        coordinates: [
          [from.longitude, from.latitude],
          [to.longitude, to.latitude],
        ],
      },
      mode: 'STRAIGHT_LINE',
      providerId: 'haversine-v1',
      durationSeconds: null,
    };
  },
};
