import type { RouteProvider } from './types';
import { straightLineProvider } from './straight-line-provider';
import { assertGeoPoint } from './distance';

// Composition point: swap this adapter for road routing (via a server endpoint
// if credentials are needed). Distance AND geometry must come from that provider.
export const routeProvider: RouteProvider = {
  async getRoute(from, to) {
    assertGeoPoint(from); assertGeoPoint(to);
    let response: Response;
    try {
      response = await fetch('/api/routes', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ from, to }) });
    } catch {
      return { ...await straightLineProvider.getRoute(from, to), fallbackReason: 'Sin conexión al servicio vial; tramo aproximado.' };
    }
    if (response.status === 401 || response.status === 403) throw new Error('Inicia sesión con permisos para consultar rutas.');
    if (!response.ok) return { ...await straightLineProvider.getRoute(from, to), fallbackReason: 'Ruta vial no disponible; tramo aproximado.' };
    return response.json();
  },
};
