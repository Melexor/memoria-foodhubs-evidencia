begin;
do $$
declare
  site uuid := gen_random_uuid(); other_site uuid := gen_random_uuid(); empty_site uuid := gen_random_uuid();
  product uuid := gen_random_uuid(); offer uuid := gen_random_uuid(); invalid_offer uuid := gen_random_uuid();
  directory jsonb; linked boolean;
begin
  insert into public.producer_sites(id,organization_id,source,source_id,name,commune,latitude,longitude,is_synthetic_assignment)
    values(site,'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','SITE_TEST',site::text,'Test Paine','Paine',-33.7,-70.7,true),
      (other_site,'cccccccc-cccc-cccc-cccc-cccccccccccc','SITE_TEST',other_site::text,'Test Melipilla','Melipilla',-33.6,-71,true),
      (empty_site,null,'SITE_TEST',empty_site::text,'Test sin propietario','Paine',-33.7,-70.7,false);
  insert into public.products(id,name,unit,category) values(product,product::text,'kg','Test');
  insert into public.producer_demo_offer_history(offer_id,site_id,offer_snapshot,reason)
    values(invalid_offer,site,jsonb_build_object('product_name','Demo archivada','quantity',10,'unit','kg','organization_name','Anterior'),'Fixture de historial');
  insert into public.offers(id,organization_id,product_id,quantity,price,available_from,available_until,location,created_by)
    values(offer,'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',product,100,200,current_date,current_date+10,'Origen pendiente','22222222-2222-2222-2222-222222222222');

  perform set_config('request.jwt.claims','{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}',true);
  execute 'set local role authenticated';
  directory := public.producer_site_directory();
  if exists(select 1 from jsonb_array_elements(directory->'sites') s where jsonb_array_length(s->'history') > 0) then
    raise exception 'Producer directory exposed old demo publications';
  end if;
  begin
    perform count(*) from public.producer_demo_offer_history;
    raise exception 'Producer could query archived records directly';
  exception when insufficient_privilege then null; end;
  if exists(select 1 from jsonb_array_elements(directory->'sites') s where s->>'organizationId' <> 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb') then
    raise exception 'Producer directory leaked another organization';
  end if;
  if exists(select 1 from public.producer_sites where id = other_site) then raise exception 'RLS leaked another producer site'; end if;
  begin
    perform public.assign_producer_site(empty_site,'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',null,true);
    raise exception 'Producer could assign ownership';
  exception when insufficient_privilege then null; end;
  begin
    perform public.link_offer_producer_site(offer,site);
    raise exception 'Producer could link a legacy offer without administrator review';
  exception when insufficient_privilege then null; end;
  execute 'reset role';

  perform set_config('request.jwt.claims','{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}',true);
  begin perform public.producer_site_directory(); raise exception 'Buyer could inspect producers';
  exception when insufficient_privilege then null; end;

  perform set_config('request.jwt.claims','{"sub":"55555555-5555-5555-5555-555555555555","role":"authenticated"}',true);
  directory := public.producer_site_directory();
  if not exists(select 1 from jsonb_array_elements(directory->'sites') s,
    jsonb_array_elements(s->'history') h where h->>'id'=invalid_offer::text) then
    raise exception 'Admin cannot inspect preserved history';
  end if;
  perform public.assign_producer_site(empty_site,'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',null,true);
  begin
    perform public.assign_producer_site(empty_site,'cccccccc-cccc-cccc-cccc-cccccccccccc',null,true);
    raise exception 'Stale ownership update accepted';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.assign_producer_site(empty_site,'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',true);
    raise exception 'Site assigned to a buyer';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.link_offer_producer_site(offer,other_site);
    raise exception 'Cross-organization link accepted';
  exception when check_violation then null; end;
  if (select producer_site_id from public.offers where id = offer) is not null then raise exception 'Rejected link modified legacy offer'; end if;
  perform public.link_offer_producer_site(offer,site);
  select producer_site_id = site and is_synthetic and location = 'Test Paine · Paine' into linked from public.offers where id = offer;
  if not coalesce(linked,false) then raise exception 'Explicit linking did not preserve site/demo identity'; end if;
  begin
    update public.producer_sites set organization_id = 'cccccccc-cccc-cccc-cccc-cccccccccccc' where id = site;
    raise exception 'Ownership changed underneath a linked offer';
  exception when check_violation then null; end;
  begin
    insert into public.offers(id,organization_id,product_id,quantity,price,available_from,available_until,location,created_by,producer_site_id)
      values(invalid_offer,'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',product,100,200,current_date,current_date+10,'Invalid','22222222-2222-2222-2222-222222222222',other_site);
    raise exception 'Cross-organization offer insert accepted';
  exception when check_violation then null; end;
end $$;
rollback;
