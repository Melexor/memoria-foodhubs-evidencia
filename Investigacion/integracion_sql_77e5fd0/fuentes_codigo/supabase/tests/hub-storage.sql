-- Read/write behavior checks run in one transaction and leave no persisted data.
begin;

do $$
declare
  organization_id uuid := gen_random_uuid();
  hub_id uuid := gen_random_uuid();
  peak_hub_id uuid := gen_random_uuid();
  overdue_hub_id uuid := gen_random_uuid();
  actor uuid := '55555555-5555-5555-5555-555555555555';
  allocation public.hub_storage_allocations;
  cancelled public.hub_storage_allocations;
  load record;
  now_at timestamptz := clock_timestamp();
begin
  insert into public.organizations(id, name, type) values(organization_id, 'Storage SQL test', 'FOOD_HUB');
  insert into public.food_hubs(id, organization_id, slug, name, commune, reference, latitude, longitude, capacity_kg)
  values
    (hub_id, organization_id, hub_id::text, 'History test', 'Santiago', 'SQL fixture', -33.45, -70.65, 1000),
    (peak_hub_id, organization_id, peak_hub_id::text, 'Peak test', 'Santiago', 'SQL fixture', -33.45, -70.65, 1000),
    (overdue_hub_id, organization_id, overdue_hub_id::text, 'Overdue test', 'Santiago', 'SQL fixture', -33.45, -70.65, 1000);
  perform set_config('test.storage_hub_id', hub_id::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', actor, 'role', 'authenticated')::text, true);

  -- A past reservation can be reconstructed after reception and dispatch.
  insert into public.hub_storage_allocations(food_hub_id, reference, quantity_kg, reserved_at, expected_arrival_at, expected_departure_at, created_by)
  values(hub_id, 'History lot', 400, now_at - interval '4 hours', now_at - interval '3 hours', now_at + interval '1 hour', actor)
  returning * into allocation;
  select * into load from public.food_hub_capacity_at(now_at) where food_hub_id = hub_id;
  if load.reserved_kg <> 400 or load.occupied_kg <> 0 or load.available_kg <> 600 then raise exception 'Reservation load is incorrect'; end if;
  allocation := public.transition_hub_storage(allocation.id, 'RECEIVED');
  select * into load from public.food_hub_capacity_at(clock_timestamp()) where food_hub_id = hub_id;
  if load.reserved_kg <> 0 or load.occupied_kg <> 400 or load.available_kg <> 600 then raise exception 'Receipt double-counted or lost stock'; end if;
  allocation := public.transition_hub_storage(allocation.id, 'DISPATCHED');
  select * into load from public.food_hub_capacity_at(clock_timestamp()) where food_hub_id = hub_id;
  if load.available_kg <> 1000 then raise exception 'Dispatch did not free storage'; end if;
  select * into load from public.food_hub_capacity_at(now_at - interval '1 hour') where food_hub_id = hub_id;
  if load.reserved_kg <> 400 or load.occupied_kg <> 0 then raise exception 'Reservation history was lost'; end if;
  select * into load from public.food_hub_capacity_at(allocation.received_at) where food_hub_id = hub_id;
  if load.occupied_kg <> 400 or load.reserved_kg <> 0 then raise exception 'Physical history was lost'; end if;
  begin
    perform public.transition_hub_storage(allocation.id, 'RECEIVED');
    raise exception 'Backward transition accepted';
  exception when invalid_parameter_value then null; end;

  insert into public.hub_storage_allocations(food_hub_id, reference, quantity_kg, reserved_at, expected_arrival_at, expected_departure_at, created_by)
  values(hub_id, 'Cancelled lot', 200, now_at - interval '4 hours', now_at - interval '3 hours', now_at + interval '1 hour', actor)
  returning * into cancelled;
  cancelled := public.transition_hub_storage(cancelled.id, 'CANCELLED');
  select * into load from public.food_hub_capacity_at(clock_timestamp()) where food_hub_id = hub_id;
  if load.available_kg <> 1000 then raise exception 'Cancellation did not free storage'; end if;
  select * into load from public.food_hub_capacity_at(now_at - interval '1 hour') where food_hub_id = hub_id;
  if load.reserved_kg <> 600 then raise exception 'Cancellation erased historical commitments'; end if;

  -- Adjacent reservations and peak aggregation across a larger window.
  perform public.reserve_hub_storage(peak_hub_id, 600, now_at + interval '10 hours', now_at + interval '11 hours', 'Adjacent A');
  perform public.reserve_hub_storage(peak_hub_id, 600, now_at + interval '11 hours', now_at + interval '12 hours', 'Adjacent B');
  perform public.reserve_hub_storage(peak_hub_id, 400, now_at + interval '10 hours', now_at + interval '12 hours', 'Across both');
  select * into load from public.food_hub_capacity_at(now_at + interval '11 hours') where food_hub_id = peak_hub_id;
  if load.reserved_kg <> 1000 or load.available_kg <> 0 then raise exception 'Half-open interval boundary is incorrect'; end if;
  begin
    perform public.reserve_hub_storage(peak_hub_id, 0.01, now_at + interval '10 hours 30 minutes', now_at + interval '11 hours 30 minutes', 'Excess');
    raise exception 'Overbooking was accepted';
  exception when check_violation then null; end;
  begin
    perform public.reserve_hub_storage(peak_hub_id, 0.001, now_at + interval '14 hours', now_at + interval '15 hours', 'Rounding');
    raise exception 'Sub-cent quantity accepted';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.reserve_hub_storage(peak_hub_id, 10, now_at - interval '1 hour', now_at + interval '1 hour', 'Past booking');
    raise exception 'New past booking accepted';
  exception when invalid_parameter_value then null; end;

  allocation := public.reserve_hub_storage(peak_hub_id, 1000, now_at + interval '18 hours', now_at + interval '19 hours', 'Early full hub');
  allocation := public.transition_hub_storage(allocation.id, 'RECEIVED');
  select * into cancelled from public.hub_storage_allocations where food_hub_id = peak_hub_id and reference = 'Adjacent A';
  begin
    perform public.transition_hub_storage(cancelled.id, 'RECEIVED');
    raise exception 'Receipt was allowed into a full hub';
  exception when check_violation then null; end;
  select * into load from public.food_hub_capacity_at(now_at + interval '10 hours') where food_hub_id = peak_hub_id;
  if load.overcommitted_kg <> 1000 then raise exception 'Changed physical occupancy did not expose future conflict'; end if;

  -- Expected departure alone must never release physical stock.
  insert into public.hub_storage_allocations(food_hub_id, reference, quantity_kg, status, reserved_at, expected_arrival_at, expected_departure_at, received_at, created_by)
  values(overdue_hub_id, 'Still in warehouse', 800, 'RECEIVED', now_at - interval '3 days', now_at - interval '2 days', now_at - interval '1 day', now_at - interval '2 days', actor)
  returning * into allocation;
  select * into load from public.food_hub_capacity_at(now_at + interval '1 day') where food_hub_id = overdue_hub_id;
  if load.occupied_kg <> 800 or load.available_kg <> 200 then raise exception 'Overdue physical stock was released automatically'; end if;
  begin
    perform public.reserve_hub_storage(overdue_hub_id, 300, now_at + interval '1 day', now_at + interval '2 days', 'Overdue excess');
    raise exception 'Booking ignored physical stock';
  exception when check_violation then null; end;
  allocation := public.transition_hub_storage(allocation.id, 'DISPATCHED');
  perform public.reserve_hub_storage(overdue_hub_id, 300, now_at + interval '1 day', now_at + interval '2 days', 'After departure');

  -- Reservations that have not started yet can receive early only if there is room now.
  allocation := public.reserve_hub_storage(overdue_hub_id, 700, now_at + interval '3 days', now_at + interval '4 days', 'Early receipt');
  allocation := public.transition_hub_storage(allocation.id, 'RECEIVED');
  cancelled := public.reserve_hub_storage(overdue_hub_id, 300, now_at + interval '5 days', now_at + interval '6 days', 'Other early receipt');
  cancelled := public.transition_hub_storage(cancelled.id, 'RECEIVED');
  select * into load from public.food_hub_capacity_at(clock_timestamp()) where food_hub_id = overdue_hub_id;
  if load.occupied_kg <> 1000 or load.reserved_kg <> 0 then raise exception 'Early receipts did not consume physical capacity'; end if;
end
$$;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);
do $$
begin
  if exists(select 1 from public.food_hubs) then raise exception 'Producer leaked hub data'; end if;
  if exists(select 1 from public.hub_storage_allocations) then raise exception 'Producer leaked allocations'; end if;
  if exists(select 1 from public.food_hub_capacity_at(now())) then raise exception 'Producer leaked capacity RPC'; end if;
  begin
    perform public.reserve_hub_storage(current_setting('test.storage_hub_id')::uuid, 1, now() + interval '1 day', now() + interval '2 days', 'Unauthorized');
    raise exception 'Producer was allowed to reserve';
  exception when insufficient_privilege then null; end;
end
$$;
select set_config('request.jwt.claims', '{"sub":"44444444-4444-4444-4444-444444444444","role":"authenticated"}', true);
do $$
begin
  if not exists(select 1 from public.food_hubs where id = '60000000-0000-0000-0000-000000000001') then raise exception 'Hub owner cannot read its hub'; end if;
  if exists(select 1 from public.food_hubs where id = current_setting('test.storage_hub_id')::uuid) then raise exception 'Hub owner leaked another organization'; end if;
  begin
    update public.food_hubs set capacity_kg = 100000 where id = '60000000-0000-0000-0000-000000000001';
    raise exception 'Client can bypass RPC and edit total capacity';
  exception when insufficient_privilege then null; end;
  begin
    update public.hub_storage_allocations set quantity_kg = 0;
    raise exception 'Client can bypass RPC and edit allocations';
  exception when insufficient_privilege then null; end;
end
$$;
rollback;
