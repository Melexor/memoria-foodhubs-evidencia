begin;
do $$
<<fixture>>
declare
  demand_id uuid:=gen_random_uuid(); item_id uuid:=gen_random_uuid(); product_id uuid:=gen_random_uuid();
  site_id uuid:=gen_random_uuid(); offer_id uuid:=gen_random_uuid(); hub_id uuid:=gen_random_uuid(); origin_id uuid:=gen_random_uuid();
  job jsonb; retry_job jsonb; run_id uuid; manual_id uuid; response jsonb; rev bigint; snap jsonb; plan jsonb;
begin
  if has_function_privilege('authenticated','public.claim_matching_job()','execute') then raise exception 'Users can claim jobs'; end if;
  if has_function_privilege('anon','public.complete_matching_job(uuid,jsonb,text,boolean)','execute') then raise exception 'Anonymous can complete jobs'; end if;
  if has_function_privilege('service_role','public.review_matching_run(uuid,text)','execute') then raise exception 'Worker can approve'; end if;
  if has_table_privilege('service_role','public.matching_runs','insert') then raise exception 'Worker can write proposals directly'; end if;
  perform set_config('request.jwt.claims','{"sub":"55555555-5555-5555-5555-555555555555","role":"authenticated"}',true);
  insert into public.products(id,name,unit,category) values(product_id,'Automation SQL '||product_id,'kg','Test');
  insert into public.producer_sites(id,organization_id,source,source_id,name,commune,latitude,longitude)
    values(origin_id,'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','AUTO_TEST',origin_id::text,'Origen automático','Paine',-33.7,-70.7);
  insert into public.concessionaire_sites(id,organization_id,source,source_id,name,commune,latitude,longitude)
    values(site_id,'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','AUTO_TEST',site_id::text,'Destino automático','Santiago',-33.4,-70.6);
  insert into public.food_hubs(id,organization_id,slug,name,commune,reference,latitude,longitude,capacity_kg)
    values(hub_id,'dddddddd-dddd-dddd-dddd-dddddddddddd',hub_id::text,'Hub automático','Santiago','Test',-33.5,-70.6,1000);
  insert into public.offers(id,organization_id,product_id,quantity,price,available_from,available_until,location,created_by,producer_site_id)
    values(offer_id,'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',product_id,500,100,current_date,current_date+30,'Test','22222222-2222-2222-2222-222222222222',origin_id);
  insert into public.demands(id,organization_id,delivery_date,delivery_location,created_by,concessionaire_site_id)
    values(demand_id,'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',((now()+interval '10 days') at time zone 'America/Santiago')::date,'Test','11111111-1111-1111-1111-111111111111',site_id);
  insert into public.demand_items(id,demand_id,product_id,quantity) values(item_id,demand_id,product_id,400);
  if not exists(select 1 from public.matching_jobs where matching_jobs.demand_id=fixture.demand_id) then raise exception 'No transactional enqueue'; end if;
  -- Isolate claims within this rollback-only transaction.
  update public.matching_jobs set status='DONE' where matching_jobs.demand_id<>fixture.demand_id;
  job:=public.claim_matching_job();
  if job->>'demandId'<>demand_id::text or job->>'exception' is not null then raise exception 'Invalid claimed job: %',job; end if;
  if (job->'window'->>'arrivalAt')::timestamptz at time zone 'America/Santiago' <> (((now()+interval '10 days') at time zone 'America/Santiago')::date-1)+time '09:00' then raise exception 'Wrong Santiago window'; end if;
  if public.claim_matching_job() is not null then raise exception 'Two workers claimed same job'; end if;
  -- A dead lease is recovered with a new token; the old worker cannot finish.
  update public.matching_jobs set lease_until=clock_timestamp()-interval '1 second' where matching_jobs.demand_id=fixture.demand_id;
  retry_job:=public.claim_matching_job();
  if retry_job->>'leaseId'=job->>'leaseId' then raise exception 'Lease token reused'; end if;
  begin
    perform public.complete_matching_job((job->>'leaseId')::uuid,null,'Old worker',false);
    raise exception 'Expired worker completed job';
  exception when check_violation then null; end;
  job:=retry_job;
  snap:=job->'snapshot';
  plan:=jsonb_build_object('policy','distance-capacity-kg-v1','window',job->'window','asOf',job->'asOf',
    'lines',jsonb_build_array(jsonb_build_object('demandId',demand_id,'offerId',offer_id,'demandItemId',item_id,'quantity',400,'unitPrice',100,
      'pickup',jsonb_build_object('id',origin_id),'delivery',jsonb_build_object('id',site_id),'hub',jsonb_build_object('id',hub_id),'journey','{}'::jsonb)),
    'coverage','[]'::jsonb,'productCost',40000);
  run_id:=public.complete_matching_job((job->>'leaseId')::uuid,jsonb_build_object('snapshot',snap,'plan',plan,'window',job->'window'));
  if public.complete_matching_job((job->>'leaseId')::uuid,jsonb_build_object('plan',plan))<>run_id then raise exception 'Completion not idempotent'; end if;
  if exists(select 1 from public.matching_assignments where matching_assignments.offer_id=fixture.offer_id) then raise exception 'Calculation reserved stock'; end if;
  -- Stock changes stale the stored run, without replacing its approved content.
  update public.offers set price=101 where id=offer_id;
  response:=public.review_matching_run(run_id,'APPROVE');
  if response->>'error' is null or (select status from public.matching_runs where id=run_id)<>'OBSOLETE' then raise exception 'Stale proposal approved'; end if;
  update public.offers set price=100 where id=offer_id;
  select revision into rev from public.matching_automation_state where id;
  manual_id:=public.save_manual_matching_run(demand_id,rev,snap,plan);
  perform set_config('request.jwt.claims','{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}',true);
  begin perform public.review_matching_run(manual_id,'APPROVE'); raise exception 'Producer approved'; exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claims','{"sub":"55555555-5555-5555-5555-555555555555","role":"authenticated"}',true);
  response:=public.review_matching_run(manual_id,'APPROVE');
  if response->>'planId'<>manual_id::text then raise exception 'Approval failed: %',response; end if;
  response:=public.review_matching_run(manual_id,'APPROVE');
  if response->>'planId'<>manual_id::text or (select count(*) from public.matching_assignments where plan_id=manual_id)<>1 then raise exception 'Approval not idempotent'; end if;
  -- A job whose inputs change while computing must requeue and keep its old run obsolete.
  update public.matching_jobs set status='DONE' where matching_jobs.demand_id<>fixture.demand_id;
  job:=public.claim_matching_job();
  update public.offers set price=102 where id=offer_id;
  run_id:=public.complete_matching_job((job->>'leaseId')::uuid,jsonb_build_object('snapshot',snap,'plan',plan,'window',job->'window'));
  if (select status from public.matching_runs where id=run_id)<>'OBSOLETE' or (select status from public.matching_jobs where matching_jobs.demand_id=fixture.demand_id)<>'PENDING' then raise exception 'Lost event during processing'; end if;
  -- Bounded retries retain the reason and require explicit new work after three failures.
  update public.matching_jobs set status='DONE' where matching_jobs.demand_id<>fixture.demand_id;
  for rev in 1..3 loop
    update public.matching_jobs set next_attempt_at=clock_timestamp() where matching_jobs.demand_id=fixture.demand_id;
    job:=public.claim_matching_job();
    perform public.complete_matching_job((job->>'leaseId')::uuid,null,'Controlled failure',true);
  end loop;
  if (select status from public.matching_jobs where matching_jobs.demand_id=fixture.demand_id)<>'FAILED' then raise exception 'Retries not bounded'; end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}',true);
do $$ begin
  if exists(select 1 from public.matching_runs) or exists(select 1 from public.matching_jobs) or exists(select 1 from public.matching_automation_state) or exists(select 1 from public.matching_latest_runs) then
    raise exception 'Ordinary user can read global matching data';
  end if;
end $$;
reset role;
rollback;
