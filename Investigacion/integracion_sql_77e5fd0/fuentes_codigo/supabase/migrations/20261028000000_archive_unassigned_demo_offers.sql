-- Preserve the old pilot publications before removing the blanket Paine assignment.
-- No commercial commitments or real publications may be silently archived.
create table public.producer_demo_offer_history (
  offer_id uuid primary key,
  site_id uuid not null references public.producer_sites(id) on delete restrict,
  offer_snapshot jsonb not null,
  reason text not null,
  archived_at timestamptz not null default clock_timestamp()
);
alter table public.producer_demo_offer_history enable row level security;
revoke all on public.producer_demo_offer_history from public, anon, authenticated;

do $$
declare site_id uuid;
begin
  for site_id in select id from public.producer_sites
    where source='CIREN_RM_2025' and upper(trim(commune)) not in ('PAINE','MELIPILLA')
      and organization_id='bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb' and is_synthetic_assignment
    order by id for update
  loop
    perform 1 from public.offers where producer_site_id=site_id order by id for update;
    if exists(select 1 from public.offers f where f.producer_site_id=site_id
      and (not f.is_synthetic or f.organization_id<>'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb')) then
      raise exception 'El predio % tiene ofertas fuera del piloto; revisar antes de archivar', site_id;
    end if;
    if exists(select 1 from public.matching_assignments a join public.offers f on f.id=a.offer_id
      where f.producer_site_id=site_id) then
      raise exception 'El predio % tiene compromisos históricos de matching; no se modifica', site_id;
    end if;
    insert into public.producer_demo_offer_history(offer_id,site_id,offer_snapshot,reason)
      select f.id,site_id,to_jsonb(f) || jsonb_build_object('product_name',p.name,'unit',p.unit,
        'organization_name',o.name,'site_name',s.name,'commune',s.commune),
        'Asignación demo inicial a Paine retirada: comuna pendiente de productor'
      from public.offers f join public.products p on p.id=f.product_id
        join public.organizations o on o.id=f.organization_id join public.producer_sites s on s.id=f.producer_site_id
      where f.producer_site_id=site_id;
    delete from public.offers where producer_site_id=site_id;
    update public.producer_sites set organization_id=null,is_synthetic_assignment=false where id=site_id;
  end loop;
end $$;

create or replace function public.producer_site_directory() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare is_admin boolean := private.is_matching_admin(); org uuid := public.current_organization_id();
begin
  if not is_admin and not exists(select 1 from public.organizations where id=org and type='PRODUCER') then
    raise exception 'Acceso exclusivo para productores y administración' using errcode='42501';
  end if;
  return jsonb_build_object(
    'organizations',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name) order by name)
      from public.organizations where type='PRODUCER' and (is_admin or id=org)),'[]'::jsonb),
    'sites',coalesce((select jsonb_agg(jsonb_build_object(
      'id',s.id,'name',s.name,'commune',s.commune,'source',s.source,'sourceId',s.source_id,
      'organizationId',s.organization_id,'organizationName',o.name,
      'synthetic',s.is_synthetic_assignment,'species',coalesce(s.source_record->'especies','[]'::jsonb),
      'offers',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'product',p.name,
        'quantity',f.quantity,'unit',p.unit,'synthetic',f.is_synthetic,'status',f.status) order by f.created_at desc,f.id)
        from public.offers f join public.products p on p.id=f.product_id where f.producer_site_id=s.id),'[]'::jsonb),
      'history',case when is_admin then coalesce((select jsonb_agg(jsonb_build_object(
        'id',h.offer_id,'product',h.offer_snapshot->>'product_name','quantity',h.offer_snapshot->'quantity',
        'unit',h.offer_snapshot->>'unit','organizationName',h.offer_snapshot->>'organization_name',
        'archivedAt',h.archived_at,'reason',h.reason) order by h.archived_at,h.offer_id)
        from public.producer_demo_offer_history h where h.site_id=s.id),'[]'::jsonb) else '[]'::jsonb end
    ) order by s.commune,s.source_id,s.id) from public.producer_sites s
    left join public.organizations o on o.id=s.organization_id where is_admin or s.organization_id=org),'[]'::jsonb),
    'unlinkedOffers',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,
      'organizationId',f.organization_id,'organizationName',o.name,
      'product',p.name,'quantity',f.quantity,'unit',p.unit,'location',f.location)
      order by o.name,f.created_at,f.id) from public.offers f
      join public.organizations o on o.id=f.organization_id join public.products p on p.id=f.product_id
      where f.producer_site_id is null and (is_admin or f.organization_id=org)),'[]'::jsonb)
  );
end $$;
