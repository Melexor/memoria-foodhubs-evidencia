-- Geographic identity belongs to the site, not to each offer/demand.
create table public.producer_sites (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid references public.organizations(id) on delete restrict,
  source text not null,
  source_id text not null,
  name text not null,
  commune text not null,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  source_record jsonb not null default '{}',
  is_synthetic_assignment boolean not null default false,
  unique(source, source_id)
);
create table public.concessionaire_sites (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid references public.organizations(id) on delete restrict,
  source text not null,
  source_id text not null,
  name text not null,
  commune text not null,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  source_record jsonb not null default '{}',
  is_synthetic_assignment boolean not null default false,
  unique(source, source_id)
);
create index producer_sites_organization_idx on public.producer_sites(organization_id);
create index concessionaire_sites_organization_idx on public.concessionaire_sites(organization_id);
alter table public.offers add column producer_site_id uuid references public.producer_sites(id) on delete restrict;
alter table public.demands add column concessionaire_site_id uuid references public.concessionaire_sites(id) on delete restrict;
alter table public.offers add column is_synthetic boolean not null default false;
alter table public.demands add column is_synthetic boolean not null default false;

create function private.is_matching_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.profiles where id = auth.uid() and platform_role = 'ADMIN')
$$;
revoke all on function private.is_matching_admin() from public, anon, authenticated;

alter table public.producer_sites enable row level security;
alter table public.concessionaire_sites enable row level security;
create policy "members read own producer sites" on public.producer_sites for select to authenticated
  using (organization_id = public.current_organization_id());
create policy "members read own concessionaire sites" on public.concessionaire_sites for select to authenticated
  using (organization_id = public.current_organization_id());
revoke all on public.producer_sites, public.concessionaire_sites from anon, authenticated;
grant select on public.producer_sites, public.concessionaire_sites to authenticated;

create table public.matching_plans (
  id uuid primary key,
  policy text not null check (policy = 'distance-capacity-kg-v1'),
  arrival_at timestamptz not null,
  departure_at timestamptz not null check (departure_at > arrival_at),
  created_by uuid not null references public.profiles(id) on delete restrict,
  created_at timestamptz not null default clock_timestamp(),
  payload jsonb not null
);
create table public.matching_assignments (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.matching_plans(id) on delete restrict,
  offer_id uuid not null references public.offers(id) on delete restrict,
  demand_item_id uuid not null references public.demand_items(id) on delete restrict,
  storage_allocation_id uuid not null unique references public.hub_storage_allocations(id) on delete restrict,
  quantity_kg numeric(12,2) not null check (quantity_kg > 0 and quantity_kg <= 9999999999.99),
  unit_price numeric(12,2) not null check (unit_price >= 0 and unit_price <= 9999999999.99),
  route_snapshot jsonb not null,
  created_at timestamptz not null default clock_timestamp()
);
create index matching_assignments_offer_idx on public.matching_assignments(offer_id);
create index matching_assignments_item_idx on public.matching_assignments(demand_item_id);
alter table public.matching_plans enable row level security;
alter table public.matching_assignments enable row level security;
revoke all on public.matching_plans, public.matching_assignments from anon, authenticated;
-- Admin-only RPCs expose the coordination scope without changing tenant RLS.

-- Separate functions avoid accessing fields from the other record type.
create function private.validate_offer_site() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.producer_site_id is not null and not exists(select 1 from public.producer_sites s
    join public.organizations o on o.id = s.organization_id
    where s.id = new.producer_site_id and s.organization_id = new.organization_id and o.type = 'PRODUCER') then
    raise exception 'El predio no pertenece a la organización productora' using errcode = '23514';
  end if;
  return new;
end
$$;
create function private.validate_demand_site() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.concessionaire_site_id is not null and not exists(select 1 from public.concessionaire_sites s
    join public.organizations o on o.id = s.organization_id
    where s.id = new.concessionaire_site_id and s.organization_id = new.organization_id and o.type = 'CONCESSIONAIRE') then
    raise exception 'La bodega no pertenece a la concesionaria' using errcode = '23514';
  end if;
  return new;
end
$$;
create trigger offers_validate_site before insert or update on public.offers
  for each row execute function private.validate_offer_site();
create trigger demands_validate_site before insert or update on public.demands
  for each row execute function private.validate_demand_site();
revoke all on function private.validate_offer_site(), private.validate_demand_site() from public, anon, authenticated;

create function public.matching_snapshot(p_arrival_at timestamptz, p_departure_at timestamptz)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if not private.is_matching_admin() then raise exception 'Matching requiere administrador de plataforma' using errcode = '42501'; end if;
  if p_arrival_at is null or p_departure_at is null or not isfinite(p_arrival_at) or not isfinite(p_departure_at)
    or p_departure_at <= p_arrival_at then raise exception 'Ventana inválida' using errcode = '22023'; end if;
  select jsonb_build_object(
    'offers', coalesce((select jsonb_agg(jsonb_build_object(
      'id', o.id, 'productId', o.product_id, 'productName', p.name, 'unit', p.unit,
      'remainingQuantity', greatest(0, o.quantity - coalesce((select sum(a.quantity_kg)
        from public.matching_assignments a join public.hub_storage_allocations s on s.id = a.storage_allocation_id
        where a.offer_id = o.id and s.status <> 'CANCELLED'), 0)),
      'price', o.price, 'availableFrom', o.available_from, 'availableUntil', o.available_until,
      'createdAt', to_char(o.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'), 'synthetic', o.is_synthetic,
      'site', case when site.id is null then null else jsonb_build_object('id', site.id, 'name', site.name,
        'latitude', site.latitude, 'longitude', site.longitude) end) order by o.id)
      from public.offers o join public.products p on p.id = o.product_id
      left join public.producer_sites site on site.id = o.producer_site_id where o.status = 'ACTIVE'), '[]'::jsonb),
    'demands', coalesce((select jsonb_agg(jsonb_build_object(
      'id', d.id, 'deliveryDate', d.delivery_date,
      'createdAt', to_char(d.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'), 'synthetic', d.is_synthetic,
      'site', case when site.id is null then null else jsonb_build_object('id', site.id, 'name', site.name,
        'latitude', site.latitude, 'longitude', site.longitude) end,
      'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'productId', i.product_id,
        'productName', p.name, 'unit', p.unit, 'remainingQuantity', greatest(0, i.quantity - coalesce((select sum(a.quantity_kg)
          from public.matching_assignments a join public.hub_storage_allocations s on s.id = a.storage_allocation_id
          where a.demand_item_id = i.id and s.status <> 'CANCELLED'), 0))) order by i.id)
        from public.demand_items i join public.products p on p.id = i.product_id where i.demand_id = d.id), '[]'::jsonb)) order by d.delivery_date, d.id)
      from public.demands d left join public.concessionaire_sites site on site.id = d.concessionaire_site_id where d.status = 'OPEN'), '[]'::jsonb),
    'hubs', coalesce((select jsonb_agg(jsonb_build_object('id', h.id, 'name', h.name,
      'latitude', h.latitude, 'longitude', h.longitude,
      'availableKg', greatest(0, h.capacity_kg - private.hub_storage_peak(h.id, p_arrival_at, p_departure_at))) order by h.id)
      from public.food_hubs h where h.is_active), '[]'::jsonb)
  ) into result;
  return result;
end
$$;

create function public.confirm_matching_plan(p_request_id uuid, p_lines jsonb, p_arrival_at timestamptz, p_departure_at timestamptz)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  entry jsonb;
  offer public.offers;
  item public.demand_items;
  demand public.demands;
  allocation public.hub_storage_allocations;
  existing public.matching_plans;
  amount numeric;
  committed numeric;
  product_unit text;
  now_at timestamptz;
begin
  if not private.is_matching_admin() then raise exception 'Matching requiere administrador de plataforma' using errcode = '42501'; end if;
  if p_request_id is null or jsonb_typeof(p_lines) is distinct from 'array' or jsonb_array_length(p_lines) not between 1 and 500 then
    raise exception 'Plan vacío o inválido (máximo 500 lotes)' using errcode = '22023'; end if;
  -- A retry with the same key cannot reserve twice, even on another connection.
  perform pg_advisory_xact_lock(hashtextextended(p_request_id::text, 0));
  select * into existing from public.matching_plans where id = p_request_id;
  if found then
    if existing.created_by <> auth.uid() or existing.payload <> p_lines or existing.arrival_at <> p_arrival_at or existing.departure_at <> p_departure_at then
      raise exception 'La clave de confirmación ya pertenece a otro plan' using errcode = '22023'; end if;
    return existing.id;
  end if;
  now_at := clock_timestamp();
  if p_arrival_at is null or p_departure_at is null or not isfinite(p_arrival_at) or not isfinite(p_departure_at)
    or p_arrival_at <= now_at or p_departure_at <= p_arrival_at or p_departure_at - p_arrival_at > interval '72 hours' then
    raise exception 'Usa una ventana futura de almacenamiento de hasta 72 horas' using errcode = '22023'; end if;

  -- Stable lock order across plans; ordinary storage operations lock only hubs.
  perform 1 from public.offers where id in (select (v->>'offerId')::uuid from jsonb_array_elements(p_lines) v) order by id for update;
  perform 1 from public.demands where id in (select i.demand_id from public.demand_items i
    where i.id in (select (v->>'demandItemId')::uuid from jsonb_array_elements(p_lines) v)) order by id for update;
  perform 1 from public.demand_items where id in (select (v->>'demandItemId')::uuid from jsonb_array_elements(p_lines) v) order by id for update;
  perform 1 from public.food_hubs where id in (select (v->>'hubId')::uuid from jsonb_array_elements(p_lines) v) order by id for update;
  insert into public.matching_plans(id, policy, arrival_at, departure_at, created_by, payload)
    values(p_request_id, 'distance-capacity-kg-v1', p_arrival_at, p_departure_at, auth.uid(), p_lines);
  for entry in select value from jsonb_array_elements(p_lines) loop
    amount := (entry->>'quantity')::numeric;
    if amount is null or not(amount between 0.01 and 9999999999.99) or amount <> round(amount, 2) then
      raise exception 'Cantidad inválida' using errcode = '22023'; end if;
    select * into offer from public.offers where id = (entry->>'offerId')::uuid;
    if not found then raise exception 'La oferta ya no existe' using errcode = '23514'; end if;
    select * into item from public.demand_items where id = (entry->>'demandItemId')::uuid;
    if not found then raise exception 'El ítem ya no existe' using errcode = '23514'; end if;
    select * into demand from public.demands where id = item.demand_id;
    select unit into product_unit from public.products where id = offer.product_id;
    if offer.status <> 'ACTIVE' or demand.status <> 'OPEN' or product_unit <> 'kg' or item.product_id <> offer.product_id
      or offer.producer_site_id is null or demand.concessionaire_site_id is null
      or offer.producer_site_id is distinct from (entry->>'pickupSiteId')::uuid
      or demand.concessionaire_site_id is distinct from (entry->>'deliverySiteId')::uuid
      or offer.price is distinct from (entry->>'unitPrice')::numeric
      or not ((p_arrival_at at time zone 'America/Santiago')::date between offer.available_from and offer.available_until)
      or demand.delivery_date <> (p_departure_at at time zone 'America/Santiago')::date then
      raise exception 'La propuesta cambió: recalcula producto, fechas, ubicación o precio' using errcode = '23514'; end if;
    select coalesce(sum(a.quantity_kg), 0) into committed from public.matching_assignments a
      join public.hub_storage_allocations s on s.id = a.storage_allocation_id where a.offer_id = offer.id and s.status <> 'CANCELLED';
    if committed + amount > offer.quantity then raise exception 'Stock insuficiente: recalcula el matching' using errcode = '23514'; end if;
    select coalesce(sum(a.quantity_kg), 0) into committed from public.matching_assignments a
      join public.hub_storage_allocations s on s.id = a.storage_allocation_id where a.demand_item_id = item.id and s.status <> 'CANCELLED';
    if committed + amount > item.quantity then raise exception 'La demanda ya tiene esa cantidad asignada' using errcode = '23514'; end if;
    allocation := public.reserve_hub_storage((entry->>'hubId')::uuid, amount, p_arrival_at, p_departure_at,
      'Match ' || left(p_request_id::text, 8) || ' · ' || left(item.id::text, 8));
    insert into public.matching_assignments(plan_id, offer_id, demand_item_id, storage_allocation_id, quantity_kg, unit_price, route_snapshot)
      values(p_request_id, offer.id, item.id, allocation.id, amount, offer.price, coalesce(entry->'route', '{}'::jsonb));
  end loop;
  return p_request_id;
end
$$;

-- Existing stock commitments survive dispatch: dispatch releases hub space, not
-- a producer's sold stock. Only cancelling a pending storage lot releases both.
create function private.protect_matching_commitments() returns trigger
language plpgsql security definer set search_path = '' as $$
declare committed numeric;
begin
  if tg_table_name = 'offers' then
    select coalesce(sum(a.quantity_kg), 0) into committed from public.matching_assignments a
      join public.hub_storage_allocations s on s.id = a.storage_allocation_id where a.offer_id = old.id and s.status <> 'CANCELLED';
    if committed > new.quantity or (committed > 0 and (new.product_id <> old.product_id or
      new.producer_site_id is distinct from old.producer_site_id or new.organization_id <> old.organization_id or
      new.available_from <> old.available_from or new.available_until <> old.available_until)) then
      raise exception 'La oferta tiene compromisos: cancela los lotes pendientes antes de modificarla' using errcode = '23514'; end if;
  elsif tg_table_name = 'demand_items' then
    select coalesce(sum(a.quantity_kg), 0) into committed from public.matching_assignments a
      join public.hub_storage_allocations s on s.id = a.storage_allocation_id where a.demand_item_id = old.id and s.status <> 'CANCELLED';
    if committed > new.quantity or (committed > 0 and (new.product_id <> old.product_id or new.demand_id <> old.demand_id)) then
      raise exception 'El ítem tiene cantidades comprometidas' using errcode = '23514'; end if;
  elsif tg_table_name = 'demands' and (new.delivery_date <> old.delivery_date or new.organization_id <> old.organization_id or
    new.concessionaire_site_id is distinct from old.concessionaire_site_id or new.status = 'CANCELLED') then
    if exists(select 1 from public.matching_assignments a join public.demand_items i on i.id = a.demand_item_id
      join public.hub_storage_allocations s on s.id = a.storage_allocation_id where i.demand_id = old.id and s.status <> 'CANCELLED') then
      raise exception 'La demanda tiene compromisos: gestiona sus lotes antes de modificarla' using errcode = '23514'; end if;
  end if;
  return new;
end
$$;
create trigger offers_protect_matching before update on public.offers for each row execute function private.protect_matching_commitments();
create trigger items_protect_matching before update on public.demand_items for each row execute function private.protect_matching_commitments();
create trigger demands_protect_matching before update on public.demands for each row execute function private.protect_matching_commitments();
revoke all on function private.protect_matching_commitments() from public, anon, authenticated;

create function public.matching_history() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_matching_admin() then raise exception 'Matching requiere administrador de plataforma' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(row_to_json(t)) from (select a.id, a.plan_id, a.quantity_kg, a.unit_price,
    p.name as product_name, site.name as pickup_name, destination.name as delivery_name, h.name as hub_name,
    s.id as storage_allocation_id, s.status, s.expected_arrival_at, s.expected_departure_at, a.created_at
    from public.matching_assignments a join public.offers o on o.id = a.offer_id
    join public.products p on p.id = o.product_id join public.producer_sites site on site.id = o.producer_site_id
    join public.demand_items i on i.id = a.demand_item_id join public.demands d on d.id = i.demand_id
    join public.concessionaire_sites destination on destination.id = d.concessionaire_site_id
    join public.hub_storage_allocations s on s.id = a.storage_allocation_id join public.food_hubs h on h.id = s.food_hub_id
    order by a.created_at desc, a.id limit 100) t), '[]'::jsonb);
end
$$;
revoke all on function public.matching_snapshot(timestamptz,timestamptz),
  public.confirm_matching_plan(uuid,jsonb,timestamptz,timestamptz), public.matching_history() from public, anon;
grant execute on function public.matching_snapshot(timestamptz,timestamptz),
  public.confirm_matching_plan(uuid,jsonb,timestamptz,timestamptz), public.matching_history() to authenticated;
