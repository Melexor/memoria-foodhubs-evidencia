export type GeoPoint = Readonly<{
  latitude: number;
  longitude: number;
}>;

/** GeoJSON uses [longitude, latitude], unlike Leaflet's [latitude, longitude]. */
export type RouteGeometry = {
  type: 'LineString';
  coordinates: [number, number][];
};

export type Route = {
  distanceMeters: number;
  geometry: RouteGeometry;
  mode: 'STRAIGHT_LINE' | 'ROAD';
  providerId: string;
  durationSeconds: number | null;
  fallbackReason?: string;
};

/** A road provider can perform an HTTP request without changing callers. */
export interface RouteProvider {
  getRoute(from: GeoPoint, to: GeoPoint): Promise<Route>;
}
