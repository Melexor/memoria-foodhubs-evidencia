begin;
do $$
<<transaction_test>>
declare
  site_id uuid := gen_random_uuid();
  destination_id uuid := gen_random_uuid();
  product_id uuid := gen_random_uuid();
  offer_id uuid := gen_random_uuid();
  demand_id uuid := gen_random_uuid();
  item_id uuid := gen_random_uuid();
  hub_id uuid := gen_random_uuid();
  plan_id uuid := gen_random_uuid();
  other_hub uuid := gen_random_uuid();
  actor text;
  data jsonb;
  start_at timestamptz := clock_timestamp() + interval '10 days';
  end_at timestamptz := clock_timestamp() + interval '11 days';
begin
  perform set_config('request.jwt.claims', '{"sub":"55555555-5555-5555-5555-555555555555","role":"authenticated"}', true);
  insert into public.producer_sites(id,organization_id,source,source_id,name,commune,latitude,longitude)
    values(site_id,'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','TRANSACTIONS_TEST',site_id::text,'Predio test','Santiago',-33.4,-70.6);
  insert into public.concessionaire_sites(id,organization_id,source,source_id,name,commune,latitude,longitude)
    values(destination_id,'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','TRANSACTIONS_TEST',destination_id::text,'Bodega test','Santiago',-33.4,-70.6);
  insert into public.products(id,name,unit,category) values(product_id,product_id::text,'kg','SQL fixture');
  insert into public.offers(id,organization_id,product_id,quantity,price,available_from,available_until,location,created_by,producer_site_id)
    values(offer_id,'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',product_id,1000,100,current_date,current_date+30,'SQL fixture','22222222-2222-2222-2222-222222222222',site_id);
  insert into public.demands(id,organization_id,delivery_date,delivery_location,created_by,concessionaire_site_id)
    values(demand_id,'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',(end_at at time zone 'America/Santiago')::date,'SQL fixture','11111111-1111-1111-1111-111111111111',destination_id);
  insert into public.demand_items(id,demand_id,product_id,quantity) values(item_id,demand_id,product_id,1000);
  insert into public.food_hubs(id,organization_id,slug,name,commune,reference,latitude,longitude,capacity_kg)
    values(hub_id,'dddddddd-dddd-dddd-dddd-dddddddddddd',hub_id::text,'Transaction test','Santiago','SQL fixture',-33.4,-70.6,2000);
  perform public.confirm_matching_plan(plan_id, jsonb_build_array(jsonb_build_object('offerId',offer_id,
    'demandItemId',item_id,'hubId',hub_id,'quantity',250,'unitPrice',100,'pickupSiteId',site_id,'deliverySiteId',destination_id)), start_at,end_at);

  data := public.admin_transactions(1,null,hub_id);
  if (data->>'total')::integer <> 1 or jsonb_array_length(data->'rows') <> 1 then raise exception 'Transaction pagination/count failed'; end if;
  if data#>>'{rows,0,offer_id}' <> offer_id::text or data#>>'{rows,0,demand_id}' <> demand_id::text
    or data#>>'{rows,0,food_hub_id}' <> hub_id::text then raise exception 'Broken transaction links'; end if;
  if (data#>>'{rows,0,product_cost}')::numeric <> 25000 then raise exception 'Incorrect confirmed cost'; end if;
  if (public.admin_transactions(1,'CANCELLED',hub_id)->>'total')::integer <> 0 then raise exception 'Status filter ignored'; end if;
  if (public.admin_transactions(1,null,other_hub)->>'total')::integer <> 0 then raise exception 'Hub filter ignored'; end if;
  if jsonb_array_length(public.admin_transactions(2,null,hub_id)->'rows') <> 0 then raise exception 'Pagination repeats rows'; end if;
  begin perform public.admin_transactions(0,null,null); raise exception 'Bad page accepted'; exception when invalid_parameter_value then null; end;
  begin perform public.admin_transactions(1,'DELIVERED',null); raise exception 'Bad status accepted'; exception when invalid_parameter_value then null; end;

  -- Historical links must work even when an offer/hub no longer accepts matching.
  update public.offers set status='PAUSED' where id=offer_id;
  update public.food_hubs set is_active=false where id=hub_id;
  data := public.admin_offer_detail(offer_id);
  if data->>'status' <> 'PAUSED' or (data->>'committed_quantity')::numeric <> 250 then raise exception 'Admin cannot inspect historical offer commitments'; end if;
  data := public.admin_demand_detail(demand_id);
  if (data#>>'{items,0,committed_quantity}')::numeric <> 250 then raise exception 'Admin demand commitment wrong'; end if;
  if public.admin_offer_detail(gen_random_uuid()) is not null or public.admin_demand_detail(gen_random_uuid()) is not null then raise exception 'Missing entities not reported as null'; end if;
  if (public.admin_transactions(1,null,hub_id)#>>'{rows,0,hub_active}')::boolean then raise exception 'Inactive hub history lost'; end if;
  perform public.transition_hub_storage((select storage_allocation_id from public.matching_assignments a where a.offer_id=transaction_test.offer_id),'CANCELLED');
  update public.offers set producer_site_id=null where id=offer_id;
  update public.demands set concessionaire_site_id=null where id=demand_id;
  if (public.admin_transactions(1,'CANCELLED',hub_id)->>'total')::integer <> 1 then
    raise exception 'Cancelled history disappeared after detaching current locations'; end if;

  foreach actor in array array['11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','44444444-4444-4444-4444-444444444444'] loop
    perform set_config('request.jwt.claims',json_build_object('sub',actor,'role','authenticated')::text,true);
    begin perform public.admin_transactions(1,null,null); raise exception 'Ordinary user accessed transactions'; exception when insufficient_privilege then null; end;
    begin perform public.admin_offer_detail(offer_id); raise exception 'Ordinary user used admin offer reader'; exception when insufficient_privilege then null; end;
    begin perform public.admin_demand_detail(demand_id); raise exception 'Ordinary user used admin demand reader'; exception when insufficient_privilege then null; end;
  end loop;
  if has_function_privilege('anon','public.admin_transactions(integer,text,uuid)','EXECUTE') then raise exception 'Anonymous transaction reader allowed'; end if;
end
$$;
rollback;
