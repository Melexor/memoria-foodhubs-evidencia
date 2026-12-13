-- Read-only coordination views. Do not broaden tenant policies for normal users.
create or replace function public.admin_transactions(p_page integer default 1, p_status text default null, p_hub_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if not private.is_matching_admin() then raise exception 'Transacciones requiere administrador de plataforma' using errcode = '42501'; end if;
  if p_page is null or p_page < 1 or p_page > 1000000 or
    (p_status is not null and p_status not in ('RESERVED','RECEIVED','DISPATCHED','CANCELLED')) then
    raise exception 'Página o estado inválido' using errcode = '22023'; end if;
  with transactions as (
    select a.id, a.plan_id, a.offer_id, a.demand_item_id, d.id as demand_id,
      s.food_hub_id, h.name as hub_name, h.is_active as hub_active,
      o.organization_id as producer_organization_id, producer.name as producer_name,
      d.organization_id as buyer_organization_id, buyer.name as buyer_name,
      coalesce(site.name, o.location) as pickup_name, coalesce(destination.name, d.delivery_location) as delivery_name,
      p.name as product_name, a.quantity_kg, a.unit_price,
      round(a.quantity_kg * a.unit_price, 2) as product_cost,
      s.status, s.expected_arrival_at, s.expected_departure_at,
      s.received_at, s.dispatched_at, s.cancelled_at, a.created_at,
      (o.is_synthetic or d.is_synthetic) as is_synthetic
    from public.matching_assignments a
    join public.offers o on o.id = a.offer_id
    join public.organizations producer on producer.id = o.organization_id
    left join public.producer_sites site on site.id = o.producer_site_id
    join public.products p on p.id = o.product_id
    join public.demand_items i on i.id = a.demand_item_id
    join public.demands d on d.id = i.demand_id
    join public.organizations buyer on buyer.id = d.organization_id
    left join public.concessionaire_sites destination on destination.id = d.concessionaire_site_id
    join public.hub_storage_allocations s on s.id = a.storage_allocation_id
    join public.food_hubs h on h.id = s.food_hub_id
    where (p_status is null or s.status::text = p_status) and (p_hub_id is null or s.food_hub_id = p_hub_id)
  ), page_rows as (
    select * from transactions order by created_at desc, id desc limit 25 offset ((p_page - 1) * 25)
  ) select jsonb_build_object('rows', coalesce((select jsonb_agg(to_jsonb(r) order by r.created_at desc, r.id desc) from page_rows r), '[]'::jsonb),
    'total', (select count(*) from transactions), 'page', p_page, 'pageSize', 25) into result;
  return result;
end
$$;

create or replace function public.admin_offer_detail(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if not private.is_matching_admin() then raise exception 'Detalle requiere administrador de plataforma' using errcode = '42501'; end if;
  select to_jsonb(t) into result from (
    select o.id, o.quantity, o.price, o.available_from, o.available_until, o.location, o.status, o.is_synthetic,
      p.name as product_name, p.unit, org.name as organization_name, s.name as site_name,
      s.latitude, s.longitude,
      coalesce((select sum(a.quantity_kg) from public.matching_assignments a
        join public.hub_storage_allocations storage on storage.id = a.storage_allocation_id
        where a.offer_id = o.id and storage.status <> 'CANCELLED'),0) as committed_quantity
    from public.offers o join public.products p on p.id = o.product_id
    join public.organizations org on org.id = o.organization_id
    left join public.producer_sites s on s.id = o.producer_site_id where o.id = p_id
  ) t;
  return result;
end
$$;

create or replace function public.admin_demand_detail(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare result jsonb;
begin
  if not private.is_matching_admin() then raise exception 'Detalle requiere administrador de plataforma' using errcode = '42501'; end if;
  select jsonb_build_object('id', d.id, 'delivery_date', d.delivery_date,
    'delivery_location', d.delivery_location, 'status', d.status, 'is_synthetic', d.is_synthetic,
    'organization_name', org.name, 'site_name', site.name, 'latitude', site.latitude, 'longitude', site.longitude,
    'items', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'product_name', p.name,
      'unit', p.unit, 'quantity', i.quantity, 'committed_quantity', coalesce((select sum(a.quantity_kg)
        from public.matching_assignments a join public.hub_storage_allocations storage on storage.id = a.storage_allocation_id
        where a.demand_item_id = i.id and storage.status <> 'CANCELLED'),0)) order by p.name, i.id)
      from public.demand_items i join public.products p on p.id = i.product_id where i.demand_id = d.id), '[]'::jsonb))
    into result from public.demands d join public.organizations org on org.id = d.organization_id
    left join public.concessionaire_sites site on site.id = d.concessionaire_site_id where d.id = p_id;
  return result;
end
$$;

revoke all on function public.admin_transactions(integer,text,uuid), public.admin_offer_detail(uuid), public.admin_demand_detail(uuid) from public, anon;
grant execute on function public.admin_transactions(integer,text,uuid), public.admin_offer_detail(uuid), public.admin_demand_detail(uuid) to authenticated;
