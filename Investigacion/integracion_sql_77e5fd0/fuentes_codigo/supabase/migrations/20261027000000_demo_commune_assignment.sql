-- User-authorized temporary commune policy. Never inferred real ownership.
-- Existing sites from other communes are preserved pending an explicit decision.
do $$
declare assignment record;
begin
  for assignment in select * from (values
    ('PAINE', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'::uuid),
    ('MELIPILLA', 'cccccccc-cccc-cccc-cccc-cccccccccccc'::uuid)
  ) v(commune, organization_id) loop
    if exists(select 1 from public.producer_sites s where s.source='CIREN_RM_2025'
      and upper(trim(s.commune))=assignment.commune
      and s.organization_id is distinct from assignment.organization_id
      and exists(select 1 from public.offers f where f.producer_site_id=s.id)) then
      raise exception 'Hay ofertas vinculadas a otro productor; revisar antes de reasignar %', assignment.commune;
    end if;
    update public.producer_sites s set organization_id=assignment.organization_id, is_synthetic_assignment=true
      where s.source='CIREN_RM_2025' and upper(trim(s.commune))=assignment.commune
        and (s.organization_id is null or s.is_synthetic_assignment);
  end loop;
end $$;

-- The two original Papa offers in seed.sql predate site IDs. For this demo,
-- use the lowest CIREN objectid of their commune as a stable representative.
-- This does not assert that the cadastral parcel actually grows potatoes.
with legacy as (
  select f.id, s.id as site_id, s.name, s.commune
  from public.offers f
  join lateral (select s.* from public.producer_sites s
    where s.source='CIREN_RM_2025' and s.organization_id=f.organization_id
      and s.is_synthetic_assignment and upper(trim(s.commune))=upper(trim(f.location))
      and s.source_id ~ '^[0-9]+$'
    order by s.source_id::bigint,s.id limit 1) s on true
  where f.producer_site_id is null and f.product_id='10000000-0000-0000-0000-000000000001'
    and ((f.organization_id='bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
      and f.created_by='22222222-2222-2222-2222-222222222222' and f.quantity=700 and f.location='Paine')
      or (f.organization_id='cccccccc-cccc-cccc-cccc-cccccccccccc'
      and f.created_by='33333333-3333-3333-3333-333333333333' and f.quantity=500 and f.location='Melipilla'))
)
update public.offers f set producer_site_id=legacy.site_id, is_synthetic=true,
  location=legacy.name || ' · ' || legacy.commune from legacy where f.id=legacy.id;
