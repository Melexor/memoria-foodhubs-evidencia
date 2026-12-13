-- Day-only manual planning. Hours remain an internal capacity convention.
create function public.manual_matching_day_window(p_demand_id uuid,p_arrival_day date,p_departure_day date)
returns jsonb language plpgsql security definer set search_path='' as $$
declare delivery date; today date:=(clock_timestamp() at time zone 'America/Santiago')::date;
  arrival timestamptz; departure timestamptz;
begin
  if not private.is_matching_admin() then raise exception 'Acceso denegado' using errcode='42501'; end if;
  select delivery_date into delivery from public.demands where id=p_demand_id and status='OPEN';
  if not found or p_arrival_day is null or p_departure_day is null or not isfinite(p_arrival_day) or not isfinite(p_departure_day)
    or p_departure_day<>delivery or p_arrival_day<greatest(today,delivery-2) or p_arrival_day>delivery then
    raise exception 'Selecciona un día de ingreso entre los dos días previos y la entrega, sin fechas pasadas. La salida debe coincidir con la entrega.' using errcode='22023';
  end if;
  arrival:=(p_arrival_day+time '09:00') at time zone 'America/Santiago';
  departure:=(p_departure_day+time '23:59') at time zone 'America/Santiago';
  if arrival<=clock_timestamp() then arrival:=clock_timestamp()+interval '1 minute'; end if;
  if arrival>=departure or departure-arrival>interval '72 hours' then
    raise exception 'No queda una ventana válida para estos días. Selecciona otra demanda.' using errcode='22023';
  end if;
  return jsonb_build_object('arrivalAt',arrival,'departureAt',departure);
end $$;
revoke all on function public.manual_matching_day_window(uuid,date,date) from public,anon,service_role;
grant execute on function public.manual_matching_day_window(uuid,date,date) to authenticated;

create function public.matching_demand_labels() returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not private.is_matching_admin() then raise exception 'Acceso denegado' using errcode='42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'name',o.name,
    'siteName',coalesce(s.source_record->>'direccion',regexp_replace(s.name,'\s*·\s*PAE_RM_[0-9]+$',''),d.delivery_location),
    'commune',s.commune,'deliveryDate',d.delivery_date)) from public.demands d
    join public.organizations o on o.id=d.organization_id left join public.concessionaire_sites s on s.id=d.concessionaire_site_id),'[]'::jsonb);
end $$;
revoke all on function public.matching_demand_labels() from public,anon,service_role;
grant execute on function public.matching_demand_labels() to authenticated;

-- Enrich fresh snapshots without changing IDs, coordinates or historical plans.
alter function private.matching_snapshot_data(timestamptz,timestamptz) rename to matching_snapshot_base;
create function private.matching_snapshot_data(p_arrival_at timestamptz,p_departure_at timestamptz) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  result:=private.matching_snapshot_base(p_arrival_at,p_departure_at);
  result:=jsonb_set(result,'{offers}',coalesce((select jsonb_agg(case when v->'site'='null'::jsonb then v else
    jsonb_set(v,'{site}',v->'site'||jsonb_build_object('commune',s.commune,'organizationName',o.name,'species',coalesce(s.source_record->'especies','[]'::jsonb))) end)
    from jsonb_array_elements(result->'offers') v left join public.producer_sites s on s.id=(v->'site'->>'id')::uuid left join public.organizations o on o.id=s.organization_id),'[]'::jsonb));
  result:=jsonb_set(result,'{demands}',coalesce((select jsonb_agg(case when v->'site'='null'::jsonb then v else
    jsonb_set(v,'{site}',v->'site'||jsonb_build_object('commune',s.commune,'organizationName',o.name,'address',s.source_record->>'direccion')) end)
    from jsonb_array_elements(result->'demands') v left join public.concessionaire_sites s on s.id=(v->'site'->>'id')::uuid left join public.organizations o on o.id=s.organization_id),'[]'::jsonb));
  result:=jsonb_set(result,'{hubs}',coalesce((select jsonb_agg(v||jsonb_build_object('commune',h.commune)) from jsonb_array_elements(result->'hubs') v join public.food_hubs h on h.id=(v->>'id')::uuid),'[]'::jsonb));
  return result;
end $$;
revoke all on function private.matching_snapshot_base(timestamptz,timestamptz),private.matching_snapshot_data(timestamptz,timestamptz) from public,anon,authenticated,service_role;
-- Existing pending straight-line proposals must be recalculated before review.
select private.enqueue_matching('Activación de recorridos viales',true);

-- Routing can take longer than a polling interval. Renew only a still-valid lease.
create function public.matching_worker_heartbeat(p_lease_id uuid default null) returns void
language plpgsql security definer set search_path='' as $$
begin
  update public.matching_automation_state set worker_seen_at=clock_timestamp() where id;
  if p_lease_id is not null then
    update public.matching_jobs set lease_until=clock_timestamp()+interval '5 minutes'
      where lease_id=p_lease_id and status='RUNNING' and lease_until>clock_timestamp();
  end if;
end $$;
revoke all on function public.matching_worker_heartbeat(uuid) from public,anon,authenticated;
grant execute on function public.matching_worker_heartbeat(uuid) to service_role;
