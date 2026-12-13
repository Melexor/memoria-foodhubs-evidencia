import type { GeoPoint } from '@/lib/geo/types';
import type { Journey } from '@/features/network/journey';

export type MatchingSite = GeoPoint & { id: string; name: string; commune?: string; organizationName?: string; species?: readonly string[]; address?: string };
export type MatchingOffer = {
  id: string;
  productId: string;
  productName: string;
  unit: string;
  remainingQuantity: number;
  price: number;
  availableFrom: string;
  availableUntil: string;
  createdAt: string;
  site: MatchingSite | null;
  synthetic: boolean;
};
export type MatchingDemand = {
  id: string;
  deliveryDate: string;
  createdAt: string;
  site: MatchingSite | null;
  synthetic: boolean;
  items: {
    id: string;
    productId: string;
    productName: string;
    unit: string;
    remainingQuantity: number;
  }[];
};
export type MatchingHub = MatchingSite & { availableKg: number };
export type MatchingSnapshot = {
  offers: MatchingOffer[];
  demands: MatchingDemand[];
  hubs: MatchingHub[];
};
export type MatchingWindow = { arrivalAt: string; departureAt: string };
export type MatchingLine = {
  demandId: string;
  demandItemId: string;
  offerId: string;
  productId: string;
  productName: string;
  quantity: number;
  unitPrice: number;
  productCost: number;
  pickup: MatchingSite;
  delivery: MatchingSite;
  hub: MatchingHub;
  journey: Journey;
  skippedHubs: string[];
};
export type MatchingCoverage = {
  demandId: string;
  demandItemId: string;
  productName: string;
  unit: string;
  requested: number;
  proposed: number;
  shortage: number;
  status: 'COVERED' | 'PARTIAL' | 'UNCOVERED';
  diagnostics: string[];
};
export type MatchingPlan = {
  policy: string;
  asOf: string;
  window: MatchingWindow;
  lines: MatchingLine[];
  coverage: MatchingCoverage[];
  productCost: number;
  explanation?: MatchingExplanationItem[];
};
export type MatchingExplanationItem = {
  demandItemId: string; productName: string; requested: number;
  excluded: { offerId: string; reason: string }[];
  candidates: { offerId: string; pickup: string; hub: string; distanceMeters: number; price: number; offerBalance: number; hubBalance: number }[];
  decisions: { pickup: string; hub: string; quantity: number; pendingBefore: number; pendingAfter: number; offerAfter: number; hubAfter: number; reason: string }[];
};
export type MatchingActionState = {
  error?: string;
  success?: string;
  plan?: MatchingPlan;
  requestId?: string;
  runId?: string;
  snapshot?: MatchingSnapshot;
};
