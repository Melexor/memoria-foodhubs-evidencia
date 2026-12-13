-- All coordinates and capacities below are synthetic development data.
-- One demo organization operates these ten hypothetical physical sites.
insert into public.food_hubs(id, organization_id, slug, name, commune, reference, latitude, longitude, capacity_kg) values
('60000000-0000-0000-0000-000000000001', 'dddddddd-dddd-dddd-dddd-dddddddddddd', 'hub-santiago-centro', 'Hub Maipú', 'Maipú', 'Nodo demo · sector sur de Maipú', -33.525, -70.795, 1000),
('60000000-0000-0000-0000-000000000002', 'dddddddd-dddd-dddd-dddd-dddddddddddd', 'hub-estacion-central', 'Hub Talagante', 'Talagante', 'Nodo demo · corredor poniente', -33.665, -70.925, 500),
('60000000-0000-0000-0000-000000000003', 'dddddddd-dddd-dddd-dddd-dddddddddddd', 'hub-quinta-normal', 'Hub Curacaví', 'Curacaví', 'Nodo demo · corredor norponiente', -33.405, -71.125, 800),
('60000000-0000-0000-0000-000000000004', 'dddddddd-dddd-dddd-dddd-dddddddddddd', 'hub-independencia', 'Hub Lampa', 'Lampa', 'Nodo demo · sector norte de Lampa', -33.285, -70.885, 1200),
('60000000-0000-0000-0000-000000000005', 'dddddddd-dddd-dddd-dddd-dddddddddddd', 'hub-recoleta', 'Hub Colina', 'Colina', 'Nodo demo · corredor norte', -33.19, -70.675, 600),
('60000000-0000-0000-0000-000000000006', 'dddddddd-dddd-dddd-dddd-dddddddddddd', 'hub-providencia', 'Hub Lo Barnechea', 'Lo Barnechea', 'Nodo demo · corredor nororiente', -33.35, -70.51, 700),
('60000000-0000-0000-0000-000000000007', 'dddddddd-dddd-dddd-dddd-dddddddddddd', 'hub-nunoa', 'Hub Peñalolén', 'Peñalolén', 'Nodo demo · sector suroriente', -33.49, -70.525, 1500),
('60000000-0000-0000-0000-000000000008', 'dddddddd-dddd-dddd-dddd-dddddddddddd', 'hub-macul', 'Hub Puente Alto', 'Puente Alto', 'Nodo demo · corredor suroriente', -33.605, -70.575, 900),
('60000000-0000-0000-0000-000000000009', 'dddddddd-dddd-dddd-dddd-dddddddddddd', 'hub-san-miguel', 'Hub Buin', 'Buin', 'Nodo demo · corredor sur', -33.735, -70.745, 2000),
('60000000-0000-0000-0000-000000000010', 'dddddddd-dddd-dddd-dddd-dddddddddddd', 'hub-san-joaquin', 'Hub Pirque', 'Pirque', 'Nodo demo · acceso a Pirque', -33.655, -70.55, 1000)
on conflict (id) do nothing;

-- Synthetic example: 1,000 total - 300 received - 200 reserved now = 500 free.
insert into public.hub_storage_allocations(
  id, food_hub_id, reference, quantity_kg, status, reserved_at,
  expected_arrival_at, expected_departure_at, received_at, created_by
) values
('70000000-0000-0000-0000-000000000001', '60000000-0000-0000-0000-000000000001', 'Lote demo recibido', 300, 'RECEIVED', now() - interval '4 hours', now() - interval '3 hours', now() + interval '1 day', now() - interval '3 hours', '55555555-5555-5555-5555-555555555555'),
('70000000-0000-0000-0000-000000000002', '60000000-0000-0000-0000-000000000001', 'Reserva demo vigente', 200, 'RESERVED', now() - interval '1 hour', now() - interval '30 minutes', now() + interval '1 day', null, '55555555-5555-5555-5555-555555555555')
on conflict (id) do nothing;
