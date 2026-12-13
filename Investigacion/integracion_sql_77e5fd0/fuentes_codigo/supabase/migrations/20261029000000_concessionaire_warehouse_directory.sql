-- Persisted warehouse relationships, scoped to the real organization of the session.
create function public.concessionaire_warehouse_directory() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare is_admin boolean := private.is_matching_admin(); org uuid := public.current_organization_id();
begin
  if not is_admin and not exists(select 1 from public.organizations where id=org and type='CONCESSIONAIRE') then
    raise exception 'Acceso exclusivo para concesionarias y administración' using errcode='42501';
  end if;
  return jsonb_build_object(
    'organizations',coalesce((select jsonb_agg(jsonb_build_object(
      'id',o.id,'name',o.name,'userCount',(select count(*) from public.profiles p where p.organization_id=o.id),
      'demoEmail',case when is_admin then (select u.email from auth.users u join public.profiles p on p.id=u.id
        where p.organization_id=o.id and u.raw_app_meta_data->>'pae_demo'='true' order by u.id limit 1) else null end
      ) order by o.name) from public.organizations o where o.type='CONCESSIONAIRE' and (is_admin or o.id=org)),'[]'::jsonb),
    'sites',coalesce((select jsonb_agg(jsonb_build_object(
      'id',s.id,'name',s.name,'commune',s.commune,'latitude',s.latitude,'longitude',s.longitude,
      'organizationId',s.organization_id,'organizationName',o.name,
      'source',s.source,'sourceId',s.source_id,'synthetic',s.is_synthetic_assignment,'record',s.source_record,
      'demandCount',(select count(*) from public.demands d where d.concessionaire_site_id=s.id)
      ) order by o.name,s.source_id,s.id) from public.concessionaire_sites s
      left join public.organizations o on o.id=s.organization_id where is_admin or s.organization_id=org),'[]'::jsonb)
  );
end $$;

-- Demand + first product are created together: a failed item cannot leave an empty demand.
create function public.create_warehouse_demand(p_site_id uuid,p_product_id uuid,p_quantity numeric,p_delivery_date date)
returns uuid language plpgsql security definer set search_path = '' as $$
declare site public.concessionaire_sites; org uuid := public.current_organization_id(); demand_id uuid;
begin
  if auth.uid() is null or not exists(select 1 from public.organizations where id=org and type='CONCESSIONAIRE') then
    raise exception 'Sólo una concesionaria puede crear demandas' using errcode='42501';
  end if;
  select * into site from public.concessionaire_sites where id=p_site_id for update;
  if not found or site.organization_id is distinct from org then
    raise exception 'Selecciona una bodega asociada a tu organización' using errcode='23514';
  end if;
  if p_quantity is null or p_quantity <= 0 or p_quantity > 9999999999.99 or p_quantity <> round(p_quantity,2) then
    raise exception 'Indica una cantidad positiva con hasta dos decimales' using errcode='22023';
  end if;
  if p_delivery_date is null or not isfinite(p_delivery_date)
    or p_delivery_date < (clock_timestamp() at time zone 'America/Santiago')::date then
    raise exception 'La fecha de entrega debe ser hoy o posterior' using errcode='22023';
  end if;
  if not exists(select 1 from public.products where id=p_product_id) then
    raise exception 'Selecciona un producto válido' using errcode='22023';
  end if;
  insert into public.demands(organization_id,created_by,concessionaire_site_id,is_synthetic,delivery_date,delivery_location,status)
    values(org,auth.uid(),site.id,site.is_synthetic_assignment or coalesce(auth.jwt()->'app_metadata'->>'pae_demo'='true',false),
      p_delivery_date,site.name || ' · ' || site.commune,'OPEN') returning id into demand_id;
  insert into public.demand_items(demand_id,product_id,quantity) values(demand_id,p_product_id,p_quantity);
  return demand_id;
end $$;

-- Do not allow a warehouse to be transferred underneath existing tenant demands.
create function private.protect_concessionaire_site_owner() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.organization_id is not null and not exists(select 1 from public.organizations where id=new.organization_id and type='CONCESSIONAIRE') then
    raise exception 'La bodega debe pertenecer a una concesionaria' using errcode='23514';
  end if;
  if new.organization_id is distinct from old.organization_id and exists(select 1 from public.demands where concessionaire_site_id=old.id) then
    raise exception 'No se puede cambiar la concesionaria de una bodega con demandas vinculadas' using errcode='23514';
  end if;
  return new;
end $$;
create trigger concessionaire_sites_protect_owner before update of organization_id on public.concessionaire_sites
  for each row execute function private.protect_concessionaire_site_owner();

create or replace function private.validate_demand_site() returns trigger
language plpgsql security definer set search_path = '' as $$
declare owner_id uuid;
begin
  if new.concessionaire_site_id is not null then
    select s.organization_id into owner_id from public.concessionaire_sites s
      join public.organizations o on o.id=s.organization_id and o.type='CONCESSIONAIRE'
      where s.id=new.concessionaire_site_id for update of s;
    if owner_id is null or owner_id is distinct from new.organization_id then
      raise exception 'La bodega no pertenece a la concesionaria' using errcode='23514';
    end if;
  end if;
  return new;
end $$;

revoke all on function private.protect_concessionaire_site_owner() from public,anon,authenticated;
revoke all on function public.concessionaire_warehouse_directory(),public.create_warehouse_demand(uuid,uuid,numeric,date) from public,anon;
grant execute on function public.concessionaire_warehouse_directory(),public.create_warehouse_demand(uuid,uuid,numeric,date) to authenticated;
