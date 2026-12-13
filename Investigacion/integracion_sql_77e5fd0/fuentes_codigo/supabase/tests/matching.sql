begin;
do $$
<<matching_test>>
declare
  site_id uuid := gen_random_uuid();
  destination_id uuid := gen_random_uuid();
  product_id uuid := gen_random_uuid();
  offer_id uuid := gen_random_uuid();
  demand_id uuid := gen_random_uuid();
  item_id uuid := gen_random_uuid();
  other_demand uuid := gen_random_uuid();
  other_item uuid := gen_random_uuid();
  hub_id uuid := gen_random_uuid();
  plan_id uuid := gen_random_uuid();
  other_plan uuid := gen_random_uuid();
  storage_id uuid;
  lines jsonb;
  invalid_lines jsonb;
  snapshot jsonb;
  remaining numeric;
  start_at timestamptz := clock_timestamp() + interval '10 days';
  end_at timestamptz := clock_timestamp() + interval '11 days';
begin
  perform set_config('request.jwt.claims', '{"sub":"55555555-5555-5555-5555-555555555555","role":"authenticated"}', true);
  insert into public.producer_sites(id,organization_id,source,source_id,name,commune,latitude,longitude)
    values(site_id,'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','SQL_TEST',site_id::text,'Predio SQL','Paine',-33.7,-70.7);
  insert into public.concessionaire_sites(id,organization_id,source,source_id,name,commune,latitude,longitude)
    values(destination_id,'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','SQL_TEST',destination_id::text,'Bodega SQL','Santiago',-33.4,-70.6);
  insert into public.products(id,name,unit,category) values(product_id,product_id::text,'kg','SQL fixture');
  insert into public.offers(id,organization_id,product_id,quantity,price,available_from,available_until,location,created_by,producer_site_id)
    values(offer_id,'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',product_id,500,100,current_date,current_date+30,'SQL fixture','22222222-2222-2222-2222-222222222222',site_id);
  insert into public.demands(id,organization_id,delivery_date,delivery_location,created_by,concessionaire_site_id)
    values(demand_id,'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',(end_at at time zone 'America/Santiago')::date,'SQL fixture','11111111-1111-1111-1111-111111111111',destination_id);
  insert into public.demand_items(id,demand_id,product_id,quantity) values(item_id,demand_id,product_id,600);
  insert into public.demands(id,organization_id,delivery_date,delivery_location,created_by,concessionaire_site_id)
    values(other_demand,'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',(end_at at time zone 'America/Santiago')::date,'Other SQL fixture','11111111-1111-1111-1111-111111111111',destination_id);
  insert into public.demand_items(id,demand_id,product_id,quantity) values(other_item,other_demand,product_id,600);
  insert into public.food_hubs(id,organization_id,slug,name,commune,reference,latitude,longitude,capacity_kg)
    values(hub_id,'dddddddd-dddd-dddd-dddd-dddddddddddd',hub_id::text,'Matching SQL','Santiago','SQL fixture',-33.5,-70.65,700);
  lines := jsonb_build_array(jsonb_build_object('offerId',offer_id,'demandItemId',item_id,'hubId',hub_id,'quantity',400,
    'unitPrice',100,'pickupSiteId',site_id,'deliverySiteId',destination_id));
  begin
    perform public.confirm_matching_plan(other_plan, lines || jsonb_build_array(jsonb_set(jsonb_set(lines->0,'{quantity}','50'),'{demandItemId}',to_jsonb(other_item))),start_at,end_at);
    raise exception 'Mixed-demand plan accepted';
  exception when check_violation then
    if sqlerrm not like '%una sola demanda%' then raise; end if;
  end;
  if exists(select 1 from public.matching_plans where id=other_plan) or exists(select 1 from public.hub_storage_allocations where food_hub_id=hub_id) then
    raise exception 'Mixed-demand rejection leaked a plan or storage'; end if;
  perform public.confirm_matching_plan(plan_id,lines,start_at,end_at);
  perform public.confirm_matching_plan(plan_id,lines,start_at,end_at);
  if (select count(*) from public.matching_assignments where matching_assignments.plan_id = matching_test.plan_id) <> 1 then
    raise exception 'Idempotency failed'; end if;
  snapshot := public.matching_snapshot(start_at,end_at);
  select (o->>'remainingQuantity')::numeric into remaining from jsonb_array_elements(snapshot->'offers') o where o->>'id' = offer_id::text;
  if remaining <> 100 then raise exception 'Offer balance incorrect: %',remaining; end if;

  begin
    update public.offers set quantity = 399 where id = offer_id;
    raise exception 'Allowed offer quantity below commitment';
  exception when check_violation then null; end;
  begin
    update public.demands set status = 'CANCELLED' where id = demand_id;
    raise exception 'Allowed demand cancellation without resolving commitments';
  exception when check_violation then null; end;
  begin
    perform public.confirm_matching_plan(other_plan,jsonb_set(lines,'{0,quantity}','200'),start_at,end_at);
    raise exception 'Oversold an offer';
  exception when check_violation then null; end;
  if exists(select 1 from public.matching_plans where id = other_plan) then raise exception 'Failed confirmation left a plan'; end if;

  -- Failure in line 2 must roll back line 1 and its storage reservation as well.
  invalid_lines := jsonb_build_array(jsonb_set(lines->0,'{quantity}','50'),jsonb_set(lines->0,'{unitPrice}','999'));
  begin
    perform public.confirm_matching_plan(other_plan,invalid_lines,start_at,end_at);
    raise exception 'Accepted stale price';
  exception when check_violation then null; end;
  if (select count(*) from public.hub_storage_allocations where food_hub_id = hub_id) <> 1 then raise exception 'Partial plan leaked storage reservations'; end if;

  select storage_allocation_id into storage_id from public.matching_assignments a where a.plan_id = matching_test.plan_id;
  perform public.transition_hub_storage(storage_id,'CANCELLED');
  snapshot := public.matching_snapshot(start_at,end_at);
  select (o->>'remainingQuantity')::numeric into remaining from jsonb_array_elements(snapshot->'offers') o where o->>'id' = offer_id::text;
  if remaining <> 500 then raise exception 'Cancellation did not release offer stock'; end if;
  perform public.confirm_matching_plan(other_plan,lines,start_at,end_at);
  select storage_allocation_id into storage_id from public.matching_assignments a where a.plan_id = other_plan;
  perform public.transition_hub_storage(storage_id,'RECEIVED');
  perform public.transition_hub_storage(storage_id,'DISPATCHED');
  snapshot := public.matching_snapshot(start_at,end_at);
  select (o->>'remainingQuantity')::numeric into remaining from jsonb_array_elements(snapshot->'offers') o where o->>'id' = offer_id::text;
  if remaining <> 100 then raise exception 'Dispatch incorrectly replenished sold stock'; end if;

  begin
    update public.offers set producer_site_id = null where id = offer_id;
    raise exception 'Allowed physical origin to be changed after commitment';
  exception when check_violation then null; end;
  begin
    insert into public.offers(organization_id,product_id,quantity,price,available_from,available_until,location,created_by,producer_site_id)
      values('cccccccc-cccc-cccc-cccc-cccccccccccc',product_id,1,1,current_date,current_date+1,'Invalid owner','33333333-3333-3333-3333-333333333333',site_id);
    raise exception 'Accepted another organization site';
  exception when check_violation then null; end;
  if has_table_privilege('authenticated','public.matching_assignments','INSERT') then raise exception 'Direct assignment writes allowed'; end if;
  perform set_config('request.jwt.claims', '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);
  begin
    perform public.matching_snapshot(start_at,end_at);
    raise exception 'Producer accessed cross-tenant matching';
  exception when insufficient_privilege then null; end;
  begin
    perform public.confirm_matching_plan(gen_random_uuid(),lines,start_at,end_at);
    raise exception 'Producer confirmed an admin-only plan';
  exception when insufficient_privilege then null; end;
end
$$;
rollback;
