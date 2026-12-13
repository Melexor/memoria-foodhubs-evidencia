-- Dispersed synthetic planning scenario, not surveyed logistics facilities.
-- Stable IDs, organization, capacities and stored historical routes are preserved.
do $$ begin
  if exists(select 1 from public.hub_storage_allocations s join public.food_hubs h on h.id=s.food_hub_id
    where h.id in (
      '60000000-0000-0000-0000-000000000001','60000000-0000-0000-0000-000000000002',
      '60000000-0000-0000-0000-000000000003','60000000-0000-0000-0000-000000000004',
      '60000000-0000-0000-0000-000000000005','60000000-0000-0000-0000-000000000006',
      '60000000-0000-0000-0000-000000000007','60000000-0000-0000-0000-000000000008',
      '60000000-0000-0000-0000-000000000009','60000000-0000-0000-0000-000000000010')
      and h.is_synthetic and s.status in ('RESERVED','RECEIVED')) then
    raise exception 'No se pueden reubicar hubs con reservas o stock activo. Resuelve sus movimientos antes de aplicar este escenario.';
  end if;
end $$;
update public.food_hubs h set name=v.name,commune=v.commune,reference=v.reference,latitude=v.latitude,longitude=v.longitude
from (values
 ('60000000-0000-0000-0000-000000000001'::uuid,'Hub Maipú','Maipú','Nodo demo · sector sur de Maipú',-33.525,-70.795),
 ('60000000-0000-0000-0000-000000000002'::uuid,'Hub Talagante','Talagante','Nodo demo · corredor poniente',-33.665,-70.925),
 ('60000000-0000-0000-0000-000000000003'::uuid,'Hub Curacaví','Curacaví','Nodo demo · corredor norponiente',-33.405,-71.125),
 ('60000000-0000-0000-0000-000000000004'::uuid,'Hub Lampa','Lampa','Nodo demo · sector norte de Lampa',-33.285,-70.885),
 ('60000000-0000-0000-0000-000000000005'::uuid,'Hub Colina','Colina','Nodo demo · corredor norte',-33.19,-70.675),
 ('60000000-0000-0000-0000-000000000006'::uuid,'Hub Lo Barnechea','Lo Barnechea','Nodo demo · corredor nororiente',-33.35,-70.51),
 ('60000000-0000-0000-0000-000000000007'::uuid,'Hub Peñalolén','Peñalolén','Nodo demo · sector suroriente',-33.49,-70.525),
 ('60000000-0000-0000-0000-000000000008'::uuid,'Hub Puente Alto','Puente Alto','Nodo demo · corredor suroriente',-33.605,-70.575),
 ('60000000-0000-0000-0000-000000000009'::uuid,'Hub Buin','Buin','Nodo demo · corredor sur',-33.735,-70.745),
 ('60000000-0000-0000-0000-000000000010'::uuid,'Hub Pirque','Pirque','Nodo demo · acceso a Pirque',-33.655,-70.55)
) as v(id,name,commune,reference,latitude,longitude)
where h.id=v.id and h.is_synthetic and h.organization_id='dddddddd-dddd-dddd-dddd-dddddddddddd';
