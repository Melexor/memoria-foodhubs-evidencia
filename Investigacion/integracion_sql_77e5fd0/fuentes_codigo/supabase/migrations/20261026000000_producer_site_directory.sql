-- Explicit site ownership and legacy-offer linking. No inferred ownership.
create function public.producer_site_directory() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare is_admin boolean := private.is_matching_admin(); org uuid := public.current_organization_id();
begin
  if not is_admin and not exists(select 1 from public.organizations where id = org and type = 'PRODUCER') then
    raise exception 'Acceso exclusivo para productores y administración' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'organizations', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name)
      from public.organizations where type = 'PRODUCER' and (is_admin or id = org)), '[]'::jsonb),
    'sites', coalesce((select jsonb_agg(jsonb_build_object(
      'id', s.id, 'name', s.name, 'commune', s.commune, 'source', s.source, 'sourceId', s.source_id,
      'organizationId', s.organization_id, 'organizationName', o.name,
      'synthetic', s.is_synthetic_assignment, 'species', coalesce(s.source_record->'especies', '[]'::jsonb),
      'offers', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'product', p.name,
        'quantity', f.quantity, 'unit', p.unit, 'synthetic', f.is_synthetic, 'status', f.status) order by f.created_at desc, f.id)
        from public.offers f join public.products p on p.id = f.product_id where f.producer_site_id = s.id), '[]'::jsonb)
    ) order by s.commune, s.source_id, s.id) from public.producer_sites s
    left join public.organizations o on o.id = s.organization_id where is_admin or s.organization_id = org), '[]'::jsonb),
    'unlinkedOffers', coalesce((select jsonb_agg(jsonb_build_object('id', f.id,
      'organizationId', f.organization_id, 'organizationName', o.name,
      'product', p.name, 'quantity', f.quantity, 'unit', p.unit, 'location', f.location)
      order by o.name, f.created_at, f.id) from public.offers f
      join public.organizations o on o.id = f.organization_id join public.products p on p.id = f.product_id
      where f.producer_site_id is null and (is_admin or f.organization_id = org)), '[]'::jsonb)
  );
end $$;

-- Serialize offer validation with ownership changes, including direct SQL updates.
create or replace function private.validate_offer_site() returns trigger
language plpgsql security definer set search_path = '' as $$
declare owner_id uuid;
begin
  if new.producer_site_id is not null then
    select s.organization_id into owner_id from public.producer_sites s
      join public.organizations o on o.id = s.organization_id and o.type = 'PRODUCER'
      where s.id = new.producer_site_id for update of s;
    if owner_id is null or owner_id is distinct from new.organization_id then
      raise exception 'El predio no pertenece a la organización productora' using errcode = '23514';
    end if;
  end if;
  return new;
end $$;

create function private.protect_producer_site_owner() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.organization_id is not null and not exists(
    select 1 from public.organizations where id = new.organization_id and type = 'PRODUCER') then
    raise exception 'El predio sólo puede asociarse a una organización productora' using errcode = '23514';
  end if;
  if new.organization_id is distinct from old.organization_id and exists(
    select 1 from public.offers where producer_site_id = old.id) then
    raise exception 'No se puede cambiar el productor de un predio con ofertas vinculadas' using errcode = '23514';
  end if;
  return new;
end $$;
create trigger producer_sites_protect_owner before update of organization_id on public.producer_sites
  for each row execute function private.protect_producer_site_owner();

create function public.assign_producer_site(p_site_id uuid, p_organization_id uuid,
  p_expected_organization_id uuid, p_is_synthetic boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare current_owner uuid;
begin
  if not private.is_matching_admin() then
    raise exception 'Sólo administración puede asociar predios' using errcode = '42501';
  end if;
  if p_is_synthetic is null then raise exception 'Indica si la asociación es demo' using errcode = '22023'; end if;
  if not exists(select 1 from public.organizations where id = p_organization_id and type = 'PRODUCER') then
    raise exception 'Selecciona una organización productora válida' using errcode = '22023';
  end if;
  select organization_id into current_owner from public.producer_sites where id = p_site_id for update;
  if not found then raise exception 'El predio no existe' using errcode = '22023'; end if;
  if current_owner is distinct from p_expected_organization_id then
    raise exception 'La asociación cambió; actualiza la página' using errcode = '22023';
  end if;
  if exists(select 1 from public.offers where producer_site_id = p_site_id) then
    raise exception 'El predio ya tiene ofertas; su asociación no se puede modificar desde este formulario' using errcode = '23514';
  end if;
  update public.producer_sites set organization_id = p_organization_id,
    is_synthetic_assignment = p_is_synthetic where id = p_site_id;
end $$;

create function public.link_offer_producer_site(p_offer_id uuid, p_site_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare site public.producer_sites; offer public.offers;
begin
  if not private.is_matching_admin() then
    raise exception 'Sólo administración puede vincular ofertas antiguas' using errcode = '42501';
  end if;
  select * into site from public.producer_sites where id = p_site_id for update;
  if not found then raise exception 'El predio no existe' using errcode = '22023'; end if;
  select * into offer from public.offers where id = p_offer_id for update;
  if not found then raise exception 'La oferta no existe' using errcode = '22023'; end if;
  if offer.producer_site_id is not null then
    raise exception 'La oferta ya tiene predio; actualiza la página' using errcode = '22023';
  end if;
  if site.organization_id is null or site.organization_id is distinct from offer.organization_id then
    raise exception 'La oferta y el predio deben pertenecer al mismo productor' using errcode = '23514';
  end if;
  update public.offers set producer_site_id = site.id, location = site.name || ' · ' || site.commune,
    is_synthetic = offer.is_synthetic or site.is_synthetic_assignment where id = offer.id;
end $$;

revoke all on function private.protect_producer_site_owner() from public, anon, authenticated;
revoke all on function public.producer_site_directory(), public.assign_producer_site(uuid,uuid,uuid,boolean),
  public.link_offer_producer_site(uuid,uuid) from public, anon;
grant execute on function public.producer_site_directory(), public.assign_producer_site(uuid,uuid,uuid,boolean),
  public.link_offer_producer_site(uuid,uuid) to authenticated;
