// Explicit demo policy: a commune match is not evidence of real ownership.
export function pilotProducer(commune) {
  const normalized = commune.trim().normalize('NFD').replace(/[\u0300-\u036f]/g, '').toUpperCase();
  if (normalized === 'PAINE') return { organization: 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', actor: '22222222-2222-2222-2222-222222222222' };
  if (normalized === 'MELIPILLA') return { organization: 'cccccccc-cccc-cccc-cccc-cccccccccccc', actor: '33333333-3333-3333-3333-333333333333' };
  return null;
}
