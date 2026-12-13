create schema if not exists private;

create type public.hub_storage_status as enum ('RESERVED', 'RECEIVED', 'DISPATCHED', 'CANCELLED');

create table public.food_hubs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  slug text not null unique,
  name text not null,
  commune text not null,
  reference text not null,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  coordinates geography(Point, 4326) generated always as
    (st_setsrid(st_makepoint(longitude, latitude), 4326)::geography) stored,
  capacity_kg numeric(12,2) not null check (capacity_kg > 0 and capacity_kg <= 9999999999.99),
  is_synthetic boolean not null default true,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index food_hubs_coordinates_idx on public.food_hubs using gist (coordinates);
create index food_hubs_organization_idx on public.food_hubs (organization_id);
create trigger food_hubs_updated_at before update on public.food_hubs
  for each row execute function public.set_updated_at();

create table public.hub_storage_allocations (
  id uuid primary key default gen_random_uuid(),
  food_hub_id uuid not null references public.food_hubs(id) on delete restrict,
  reference text not null check (length(btrim(reference)) between 1 and 160),
  quantity_kg numeric(12,2) not null check (quantity_kg > 0 and quantity_kg <= 9999999999.99),
  status public.hub_storage_status not null default 'RESERVED',
  reserved_at timestamptz not null default clock_timestamp(),
  expected_arrival_at timestamptz not null,
  expected_departure_at timestamptz not null,
  received_at timestamptz,
  dispatched_at timestamptz,
  cancelled_at timestamptz,
  created_by uuid not null references public.profiles(id) on delete restrict,
  updated_at timestamptz not null default now(),
  check (expected_departure_at > expected_arrival_at),
  check (reserved_at <= expected_arrival_at),
  check (received_at is null or received_at >= reserved_at),
  check (dispatched_at is null or dispatched_at >= received_at),
  check (cancelled_at is null or cancelled_at >= reserved_at),
  check (
    (status = 'RESERVED' and received_at is null and dispatched_at is null and cancelled_at is null)
    or (status = 'RECEIVED' and received_at is not null and dispatched_at is null and cancelled_at is null)
    or (status = 'DISPATCHED' and received_at is not null and dispatched_at is not null and cancelled_at is null)
    or (status = 'CANCELLED' and received_at is null and dispatched_at is null and cancelled_at is not null)
  )
);
create index hub_storage_allocations_hub_idx on public.hub_storage_allocations(food_hub_id);
create index hub_storage_allocations_window_idx on public.hub_storage_allocations(food_hub_id, expected_arrival_at, expected_departure_at);
create trigger hub_storage_allocations_updated_at before update on public.hub_storage_allocations
  for each row execute function public.set_updated_at();

create function public.can_manage_food_hub(p_food_hub_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles p
    join public.food_hubs h on h.id = p_food_hub_id
    join public.organizations o on o.id = p.organization_id
    where p.id = auth.uid()
      and (p.platform_role = 'ADMIN' or (p.organization_id = h.organization_id and o.type = 'FOOD_HUB'))
  )
$$;
revoke all on function public.can_manage_food_hub(uuid) from public, anon;
grant execute on function public.can_manage_food_hub(uuid) to authenticated;

alter table public.food_hubs enable row level security;
alter table public.hub_storage_allocations enable row level security;
create policy "authorized users view food hubs" on public.food_hubs
  for select to authenticated using (public.can_manage_food_hub(id));
create policy "authorized users view hub allocations" on public.hub_storage_allocations
  for select to authenticated using (public.can_manage_food_hub(food_hub_id));
revoke all on public.food_hubs, public.hub_storage_allocations from anon, authenticated;
grant select on public.food_hubs, public.hub_storage_allocations to authenticated;

-- Preserve historical intervals even after a reservation has been cancelled or
-- dispatched. Receiving ends the reservation and starts physical occupancy.
create function private.hub_storage_intervals(p_food_hub_id uuid, p_ignore_id uuid default null)
returns table(quantity_kg numeric, starts_at timestamptz, ends_at timestamptz, kind text)
language sql stable set search_path = '' as $$
  select a.quantity_kg, greatest(a.reserved_at, a.expected_arrival_at),
    least(a.expected_departure_at, coalesce(a.received_at, 'infinity'), coalesce(a.cancelled_at, 'infinity')),
    'RESERVED'::text
  from public.hub_storage_allocations a
  where a.food_hub_id = p_food_hub_id and (p_ignore_id is null or a.id <> p_ignore_id)
  union all
  select a.quantity_kg, a.received_at, coalesce(a.dispatched_at, 'infinity'), 'OCCUPIED'::text
  from public.hub_storage_allocations a
  where a.food_hub_id = p_food_hub_id and a.received_at is not null
    and (p_ignore_id is null or a.id <> p_ignore_id)
$$;

create function private.hub_storage_load_at(p_food_hub_id uuid, p_at timestamptz, p_ignore_id uuid default null)
returns table(occupied_kg numeric, reserved_kg numeric)
language sql stable set search_path = '' as $$
  select coalesce(sum(i.quantity_kg) filter (where i.kind = 'OCCUPIED'), 0),
    coalesce(sum(i.quantity_kg) filter (where i.kind = 'RESERVED'), 0)
  from private.hub_storage_intervals(p_food_hub_id, p_ignore_id) i
  where i.starts_at <= p_at and p_at < i.ends_at
$$;

-- Peak simultaneous load, not the sum of all lots touching the requested window.
-- Half-open windows [arrival, departure) allow adjacent bookings to reuse space.
create function private.hub_storage_peak(p_food_hub_id uuid, p_start timestamptz, p_end timestamptz)
returns numeric language sql stable set search_path = '' as $$
  with intervals as (
    select * from private.hub_storage_intervals(p_food_hub_id)
    where starts_at < ends_at and starts_at < p_end and ends_at > p_start
  ), points as (
    select p_start as at
    union select starts_at from intervals where starts_at > p_start and starts_at < p_end
  )
  select coalesce(max((select coalesce(sum(i.quantity_kg), 0) from intervals i
    where i.starts_at <= points.at and points.at < i.ends_at)), 0) from points
$$;
revoke all on function private.hub_storage_intervals(uuid, uuid) from public, anon, authenticated;
revoke all on function private.hub_storage_load_at(uuid, timestamptz, uuid) from public, anon, authenticated;
revoke all on function private.hub_storage_peak(uuid, timestamptz, timestamptz) from public, anon, authenticated;

create function public.food_hub_capacity_at(p_at timestamptz default now())
returns table(food_hub_id uuid, capacity_kg numeric, occupied_kg numeric, reserved_kg numeric, available_kg numeric, overcommitted_kg numeric)
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_at is null or not isfinite(p_at) then raise exception 'Fecha de consulta inválida' using errcode = '22023'; end if;
  return query
    select h.id, h.capacity_kg, l.occupied_kg, l.reserved_kg,
      greatest(0, h.capacity_kg - l.occupied_kg - l.reserved_kg),
      greatest(0, l.occupied_kg + l.reserved_kg - h.capacity_kg)
    from public.food_hubs h
    cross join lateral private.hub_storage_load_at(h.id, p_at) l
    where public.can_manage_food_hub(h.id);
end
$$;

create function public.reserve_hub_storage(
  p_food_hub_id uuid, p_quantity_kg numeric, p_expected_arrival_at timestamptz,
  p_expected_departure_at timestamptz, p_reference text
)
returns public.hub_storage_allocations
language plpgsql security definer set search_path = '' as $$
declare
  hub public.food_hubs;
  allocation public.hub_storage_allocations;
  event_at timestamptz;
begin
  if not public.can_manage_food_hub(p_food_hub_id) then raise exception 'Sin permiso para este Food Hub' using errcode = '42501'; end if;
  select * into hub from public.food_hubs where id = p_food_hub_id for update;
  event_at := clock_timestamp();
  if not hub.is_active then raise exception 'El Food Hub está inactivo' using errcode = '22023'; end if;
  if p_quantity_kg is null or not (p_quantity_kg between 0.01 and 9999999999.99)
    or p_quantity_kg <> round(p_quantity_kg, 2) then
    raise exception 'La cantidad debe ser positiva y tener como máximo dos decimales' using errcode = '22023';
  end if;
  if p_expected_arrival_at is null or p_expected_departure_at is null
    or not isfinite(p_expected_arrival_at) or not isfinite(p_expected_departure_at)
    or p_expected_arrival_at < event_at or p_expected_departure_at <= p_expected_arrival_at then
    raise exception 'La ventana debe ser futura y terminar después del ingreso' using errcode = '22023';
  end if;
  if p_reference is null or length(btrim(p_reference)) not between 1 and 160 then
    raise exception 'Ingresa una referencia de 1 a 160 caracteres' using errcode = '22023';
  end if;
  if private.hub_storage_peak(hub.id, p_expected_arrival_at, p_expected_departure_at) + p_quantity_kg > hub.capacity_kg then
    raise exception 'Capacidad insuficiente durante la ventana solicitada' using errcode = '23514';
  end if;
  insert into public.hub_storage_allocations(food_hub_id, reference, quantity_kg, reserved_at, expected_arrival_at, expected_departure_at, created_by)
    values(hub.id, btrim(p_reference), p_quantity_kg, event_at, p_expected_arrival_at, p_expected_departure_at, auth.uid())
    returning * into allocation;
  return allocation;
end
$$;

create function public.transition_hub_storage(p_allocation_id uuid, p_status public.hub_storage_status)
returns public.hub_storage_allocations
language plpgsql security definer set search_path = '' as $$
declare
  hub_id uuid;
  hub public.food_hubs;
  allocation public.hub_storage_allocations;
  load record;
  event_at timestamptz;
begin
  select food_hub_id into hub_id from public.hub_storage_allocations where id = p_allocation_id;
  if hub_id is null or not public.can_manage_food_hub(hub_id) then
    raise exception 'Sin permiso para esta asignación' using errcode = '42501';
  end if;
  -- Same lock order as reservation: hub, then allocation.
  select * into hub from public.food_hubs where id = hub_id for update;
  select * into allocation from public.hub_storage_allocations where id = p_allocation_id for update;
  event_at := clock_timestamp();
  if allocation.status = p_status then return allocation; end if;
  if allocation.status = 'RESERVED' and p_status = 'RECEIVED' then
    if not hub.is_active then raise exception 'El Food Hub está inactivo' using errcode = '22023'; end if;
    select * into load from private.hub_storage_load_at(hub.id, event_at, allocation.id);
    if load.occupied_kg + load.reserved_kg + allocation.quantity_kg > hub.capacity_kg then
      raise exception 'No hay capacidad disponible para recibir el lote ahora' using errcode = '23514';
    end if;
    update public.hub_storage_allocations set status = 'RECEIVED', received_at = event_at where id = allocation.id returning * into allocation;
  elsif allocation.status = 'RECEIVED' and p_status = 'DISPATCHED' then
    update public.hub_storage_allocations set status = 'DISPATCHED', dispatched_at = event_at where id = allocation.id returning * into allocation;
  elsif allocation.status = 'RESERVED' and p_status = 'CANCELLED' then
    update public.hub_storage_allocations set status = 'CANCELLED', cancelled_at = event_at where id = allocation.id returning * into allocation;
  else
    raise exception 'Transición de almacenamiento no permitida' using errcode = '22023';
  end if;
  return allocation;
end
$$;

revoke all on function public.food_hub_capacity_at(timestamptz) from public, anon;
revoke all on function public.reserve_hub_storage(uuid, numeric, timestamptz, timestamptz, text) from public, anon;
revoke all on function public.transition_hub_storage(uuid, public.hub_storage_status) from public, anon;
grant execute on function public.food_hub_capacity_at(timestamptz) to authenticated;
grant execute on function public.reserve_hub_storage(uuid, numeric, timestamptz, timestamptz, text) to authenticated;
grant execute on function public.transition_hub_storage(uuid, public.hub_storage_status) to authenticated;
