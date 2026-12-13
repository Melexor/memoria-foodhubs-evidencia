begin;
do $$
declare
  org uuid:=gen_random_uuid(); other_org uuid:=gen_random_uuid(); actor uuid:=gen_random_uuid();
  site uuid:=gen_random_uuid(); second_site uuid:=gen_random_uuid(); other_site uuid:=gen_random_uuid();
  product uuid:=gen_random_uuid(); demand uuid; directory jsonb; before_count integer;
begin
  insert into public.organizations(id,name,type) values(org,'Warehouse test own','CONCESSIONAIRE'),(other_org,'Warehouse test other','CONCESSIONAIRE');
  insert into auth.users(id,email,aud,role,raw_app_meta_data) values(actor,actor::text||'@demo.cl','authenticated','authenticated','{"pae_demo":true}');
  insert into public.profiles(id,organization_id,name,role) values(actor,org,'Warehouse test account','ADMIN');
  insert into public.concessionaire_sites(id,organization_id,source,source_id,name,commune,latitude,longitude)
    values(site,org,'TEST',site::text,'Own warehouse','Paine',-33.7,-70.7),
      (second_site,org,'TEST',second_site::text,'Second warehouse','Paine',-33.7,-70.7),
      (other_site,other_org,'TEST',other_site::text,'Foreign warehouse','Paine',-33.7,-70.7);
  insert into public.products(id,name,unit,category) values(product,product::text,'kg','Test');
  perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','app_metadata',jsonb_build_object('pae_demo',true))::text,true);
  execute 'set local role authenticated';
  directory:=public.concessionaire_warehouse_directory();
  if jsonb_array_length(directory->'sites')<>2 or exists(select 1 from jsonb_array_elements(directory->'sites') s where s->>'organizationId'<>org::text) then
    raise exception 'Warehouse directory does not isolate the organization';
  end if;
  if exists(select 1 from public.concessionaire_sites where id=other_site) then raise exception 'RLS leaked another warehouse'; end if;
  begin perform public.create_warehouse_demand(other_site,product,10,current_date+10); raise exception 'Cross-organization demand accepted';
  exception when check_violation then null; end;
  select count(*) into before_count from public.demands;
  begin perform public.create_warehouse_demand(site,gen_random_uuid(),10,current_date+10); raise exception 'Unknown product accepted';
  exception when invalid_parameter_value then null; end;
  begin perform public.create_warehouse_demand(site,product,0,current_date+10); raise exception 'Zero quantity accepted';
  exception when invalid_parameter_value then null; end;
  if (select count(*) from public.demands)<>before_count then raise exception 'Invalid demand left a parent record'; end if;
  demand:=public.create_warehouse_demand(second_site,product,12.5,current_date+10);
  if not exists(select 1 from public.demands d join public.demand_items i on i.demand_id=d.id
    where d.id=demand and d.organization_id=org and d.created_by=actor and d.concessionaire_site_id=second_site and d.is_synthetic and i.product_id=product and i.quantity=12.5) then
    raise exception 'Demand, product, site or demo provenance are incorrect';
  end if;
  execute 'reset role';
  begin update public.concessionaire_sites set organization_id=other_org where id=second_site; raise exception 'Warehouse transferred underneath existing demand';
  exception when check_violation then null; end;
  perform set_config('request.jwt.claims','{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}',true);
  begin perform public.concessionaire_warehouse_directory(); raise exception 'Producer could inspect concessionaires';
  exception when insufficient_privilege then null; end;
  begin perform public.create_warehouse_demand(site,product,10,current_date+10); raise exception 'Producer could create a demand';
  exception when insufficient_privilege then null; end;
end $$;
rollback;
