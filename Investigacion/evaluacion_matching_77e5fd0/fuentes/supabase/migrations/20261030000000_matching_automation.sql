-- Proposals never reserve stock. Only an authenticated platform admin can approve.
create table public.matching_automation_state (
  id boolean primary key default true check(id), revision bigint not null default 1,
  arrival_hour integer not null default 9 check(arrival_hour between 0 and 23),
  departure_hour integer not null default 9 check(departure_hour between 0 and 23),
  worker_seen_at timestamptz
);
insert into public.matching_automation_state(id) values(true);
create table public.matching_jobs (
  demand_id uuid primary key references public.demands(id) on delete cascade,
  desired_revision bigint not null, claimed_revision bigint,
  status text not null default 'PENDING' check(status in ('PENDING','RUNNING','DONE','FAILED')),
  attempts integer not null default 0, next_attempt_at timestamptz not null default now(),
  lease_id uuid, lease_until timestamptz, last_error text,
  reason text not null, updated_at timestamptz not null default now()
);
create table public.matching_runs (
  id uuid primary key default gen_random_uuid(), demand_id uuid not null references public.demands(id) on delete cascade,
  source text not null check(source in ('AUTO','MANUAL')),
  revision bigint not null, policy text not null, reason text not null,
  status text not null check(status in ('PENDING','NO_COVERAGE','EXCEPTION','REJECTED','OBSOLETE','CONFIRMED')),
  snapshot jsonb, plan jsonb, error text, input_window jsonb,
  created_by uuid references public.profiles(id), reviewed_by uuid references public.profiles(id),
  created_at timestamptz not null default clock_timestamp(), reviewed_at timestamptz,
  confirmed_plan_id uuid references public.matching_plans(id),
  job_lease_id uuid unique
);
create index matching_runs_demand_created on public.matching_runs(demand_id,created_at desc);
alter table public.matching_automation_state enable row level security;
alter table public.matching_jobs enable row level security;
alter table public.matching_runs enable row level security;
revoke all on public.matching_automation_state, public.matching_jobs, public.matching_runs from anon,authenticated,service_role;
grant select on public.matching_automation_state, public.matching_jobs, public.matching_runs to authenticated;
-- RLS evaluates this boolean predicate as the reader, unlike definer RPC bodies.
grant execute on function private.is_matching_admin() to authenticated;
create policy matching_state_admin on public.matching_automation_state for select to authenticated using(private.is_matching_admin());
create policy matching_jobs_admin on public.matching_jobs for select to authenticated using(private.is_matching_admin());
create policy matching_runs_admin on public.matching_runs for select to authenticated using(private.is_matching_admin());
create view public.matching_latest_runs with (security_invoker=true) as
  select distinct on(demand_id) * from public.matching_runs order by demand_id,created_at desc,id;
revoke all on public.matching_latest_runs from anon,service_role;
grant select on public.matching_latest_runs to authenticated;

create function private.enqueue_matching(p_reason text, p_bump boolean default true) returns void
language plpgsql security definer set search_path='' as $$
declare rev bigint;
begin
  if p_bump then
    update public.matching_automation_state set revision=revision+1 where id returning revision into rev;
  else select revision into rev from public.matching_automation_state where id; end if;
  insert into public.matching_jobs(demand_id,desired_revision,reason)
    select id,rev,p_reason from public.demands where status='OPEN'
    on conflict(demand_id) do update set desired_revision=excluded.desired_revision,
      status=case when matching_jobs.status='RUNNING' then 'RUNNING' else 'PENDING' end,
      attempts=case when matching_jobs.status='RUNNING' then matching_jobs.attempts else 0 end,
      next_attempt_at=clock_timestamp(),reason=excluded.reason,updated_at=clock_timestamp();
end $$;
create function private.matching_changed() returns trigger
language plpgsql security definer set search_path='' as $$
begin perform private.enqueue_matching(tg_table_name || ' ' || tg_op); return null; end $$;
-- Statement triggers coalesce multi-row changes; queue writes share the source transaction.
create trigger automation_demands after insert or update or delete on public.demands for each statement execute function private.matching_changed();
create trigger automation_items after insert or update or delete on public.demand_items for each statement execute function private.matching_changed();
create trigger automation_offers after insert or update or delete on public.offers for each statement execute function private.matching_changed();
create trigger automation_storage after insert or update or delete on public.hub_storage_allocations for each statement execute function private.matching_changed();
create trigger automation_assignments after insert or update or delete on public.matching_assignments for each statement execute function private.matching_changed();
create trigger automation_hubs after insert or update or delete on public.food_hubs for each statement execute function private.matching_changed();
create trigger automation_producers after insert or update or delete on public.producer_sites for each statement execute function private.matching_changed();
create trigger automation_warehouses after insert or update or delete on public.concessionaire_sites for each statement execute function private.matching_changed();
create trigger automation_products after insert or update or delete on public.products for each statement execute function private.matching_changed();

-- Refactor the existing read into a private helper shared by admin and worker.
-- The complete SELECT is copied from the original migration below.
create function private.matching_snapshot_data(p_arrival_at timestamptz,p_departure_at timestamptz)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if p_arrival_at is null or p_departure_at is null or not isfinite(p_arrival_at) or not isfinite(p_departure_at) or p_departure_at<=p_arrival_at then raise exception 'Ventana inválida' using errcode='22023'; end if;
  select jsonb_build_object(
    'offers',coalesce((select jsonb_agg(jsonb_build_object(
      'id',o.id,'productId',o.product_id,'productName',p.name,'unit',p.unit,
      'remainingQuantity',greatest(0,o.quantity-coalesce((select sum(a.quantity_kg) from public.matching_assignments a join public.hub_storage_allocations s on s.id=a.storage_allocation_id where a.offer_id=o.id and s.status<>'CANCELLED'),0)),
      'price',o.price,'availableFrom',o.available_from,'availableUntil',o.available_until,
      'createdAt',to_char(o.created_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),'synthetic',o.is_synthetic,
      'site',case when site.id is null then null else jsonb_build_object('id',site.id,'name',site.name,'latitude',site.latitude,'longitude',site.longitude) end) order by o.id)
      from public.offers o join public.products p on p.id=o.product_id left join public.producer_sites site on site.id=o.producer_site_id where o.status='ACTIVE'),'[]'::jsonb),
    'demands',coalesce((select jsonb_agg(jsonb_build_object(
      'id',d.id,'deliveryDate',d.delivery_date,'createdAt',to_char(d.created_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),'synthetic',d.is_synthetic,
      'site',case when site.id is null then null else jsonb_build_object('id',site.id,'name',site.name,'latitude',site.latitude,'longitude',site.longitude) end,
      'items',coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'productId',i.product_id,'productName',p.name,'unit',p.unit,
        'remainingQuantity',greatest(0,i.quantity-coalesce((select sum(a.quantity_kg) from public.matching_assignments a join public.hub_storage_allocations s on s.id=a.storage_allocation_id where a.demand_item_id=i.id and s.status<>'CANCELLED'),0))) order by i.id)
        from public.demand_items i join public.products p on p.id=i.product_id where i.demand_id=d.id),'[]'::jsonb)) order by d.delivery_date,d.created_at,d.id)
      from public.demands d left join public.concessionaire_sites site on site.id=d.concessionaire_site_id where d.status='OPEN'),'[]'::jsonb),
    'hubs',coalesce((select jsonb_agg(jsonb_build_object('id',h.id,'name',h.name,'latitude',h.latitude,'longitude',h.longitude,
      'availableKg',greatest(0,h.capacity_kg-private.hub_storage_peak(h.id,p_arrival_at,p_departure_at))) order by h.id) from public.food_hubs h where h.is_active),'[]'::jsonb)
  ) into result;
  return result;
end $$;
create or replace function public.matching_snapshot(p_arrival_at timestamptz,p_departure_at timestamptz)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
  if not private.is_matching_admin() then raise exception 'Matching requiere administrador de plataforma' using errcode='42501'; end if;
  return private.matching_snapshot_data(p_arrival_at,p_departure_at);
end $$;

create function public.claim_matching_job() returns jsonb
language plpgsql security definer set search_path='' as $$
declare job public.matching_jobs; d public.demands; cfg public.matching_automation_state;
  arrival timestamptz; departure timestamptz; snap jsonb; message text;
begin
  update public.matching_automation_state set worker_seen_at=clock_timestamp() where id returning * into cfg;
  -- A dead worker can be replaced after its lease; retries are bounded.
  update public.matching_jobs set status=case when attempts>=3 then 'FAILED' else 'PENDING' end,
    lease_id=null,lease_until=null,last_error='El ejecutor perdió su bloqueo temporal'
    where status='RUNNING' and lease_until<clock_timestamp();
  select j.* into job from public.matching_jobs j join public.demands x on x.id=j.demand_id
    where j.status='PENDING' and j.next_attempt_at<=clock_timestamp()
    order by x.delivery_date,x.created_at,x.id for update of j skip locked limit 1;
  if not found then return null; end if;
  update public.matching_jobs set status='RUNNING',claimed_revision=desired_revision,attempts=attempts+1,
    lease_id=gen_random_uuid(),lease_until=clock_timestamp()+interval '5 minutes',updated_at=clock_timestamp()
    where demand_id=job.demand_id returning * into job;
  select * into d from public.demands where id=job.demand_id;
  arrival:=((d.delivery_date-1)+make_time(cfg.arrival_hour,0,0)) at time zone 'America/Santiago';
  departure:=(d.delivery_date+make_time(cfg.departure_hour,0,0)) at time zone 'America/Santiago';
  if d.status<>'OPEN' then message:='La demanda ya no está abierta';
  elsif arrival<=clock_timestamp() or departure<=arrival or departure-arrival>interval '72 hours' then
    message:='La ventana automática ya no es futura o válida. Configura una ventana manual.';
  else
    snap:=private.matching_snapshot_data(arrival,departure);
    snap:=jsonb_set(snap,'{demands}',coalesce((select jsonb_agg(v) from jsonb_array_elements(snap->'demands') v where v->>'id'=d.id::text),'[]'::jsonb));
    if jsonb_array_length(snap->'demands'->0->'items')=0 then message:='La demanda no tiene productos'; end if;
    if not exists(select 1 from jsonb_array_elements(snap->'demands'->0->'items') i where (i->>'remainingQuantity')::numeric>0) then message:='La demanda no tiene saldo pendiente'; end if;
  end if;
  return jsonb_build_object('demandId',job.demand_id,'leaseId',job.lease_id,'revision',job.claimed_revision,
    'reason',job.reason,'asOf',clock_timestamp(),'window',jsonb_build_object('arrivalAt',arrival,'departureAt',departure),'snapshot',snap,'exception',message);
end $$;

create function public.complete_matching_job(p_lease_id uuid,p_plan jsonb default null,p_error text default null,p_retry boolean default false)
returns uuid language plpgsql security definer set search_path='' as $$
declare job public.matching_jobs; run_id uuid; rev bigint; result_status text;
begin
  select id into run_id from public.matching_runs where job_lease_id=p_lease_id;
  if found then return run_id; end if;
  select * into job from public.matching_jobs where lease_id=p_lease_id and status='RUNNING' for update;
  if not found or job.lease_until<clock_timestamp() then raise exception 'Bloqueo del trabajo vencido' using errcode='23514'; end if;
  select revision into rev from public.matching_automation_state where id;
  if p_retry then
    update public.matching_jobs set status=case when attempts>=3 then 'FAILED' else 'PENDING' end,
      next_attempt_at=clock_timestamp()+make_interval(secs=>attempts*10),last_error=left(p_error,1000),lease_id=null,lease_until=null where demand_id=job.demand_id;
    return null;
  end if;
  if p_plan is null and p_error is null then raise exception 'Resultado vacío'; end if;
  if p_error is null and (jsonb_typeof(p_plan->'plan'->'lines') is distinct from 'array'
    or p_plan->'plan'->>'policy' is distinct from 'distance-capacity-kg-v1'
    or exists(select 1 from jsonb_array_elements(p_plan->'plan'->'lines') v where v->>'demandId' is distinct from job.demand_id::text)) then
    raise exception 'El resultado no corresponde a la demanda del trabajo' using errcode='23514';
  end if;
  result_status:=case when job.claimed_revision<>rev then 'OBSOLETE' when p_error is not null then 'EXCEPTION'
    when jsonb_array_length(p_plan->'plan'->'lines')=0 then 'NO_COVERAGE' else 'PENDING' end;
  insert into public.matching_runs(demand_id,source,revision,policy,reason,status,snapshot,plan,input_window,error,job_lease_id)
    values(job.demand_id,'AUTO',job.claimed_revision,'distance-capacity-kg-v1',job.reason,result_status,
      p_plan->'snapshot',p_plan->'plan',p_plan->'window',left(p_error,1000),p_lease_id) returning id into run_id;
  update public.matching_jobs set status=case when desired_revision<>job.claimed_revision then 'PENDING' else 'DONE' end,
    attempts=case when desired_revision<>job.claimed_revision then 0 else attempts end,lease_id=null,lease_until=null,last_error=null,
    updated_at=clock_timestamp() where demand_id=job.demand_id;
  return run_id;
end $$;

-- Manual calculation records its snapshot under the same global input revision.
create function public.save_manual_matching_run(p_demand_id uuid,p_revision bigint,p_snapshot jsonb,p_plan jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare run_id uuid; rev bigint;
begin
  if not private.is_matching_admin() then raise exception 'Acceso denegado' using errcode='42501'; end if;
  select revision into rev from public.matching_automation_state where id;
  if p_demand_id is null or p_plan->>'policy' is distinct from 'distance-capacity-kg-v1'
    or jsonb_typeof(p_plan->'lines') is distinct from 'array'
    or jsonb_array_length(p_snapshot->'demands') is distinct from 1 or p_snapshot->'demands'->0->>'id' is distinct from p_demand_id::text
    or exists(select 1 from jsonb_array_elements(p_plan->'lines') v where v->>'demandId' is distinct from p_demand_id::text)
    then raise exception 'Propuesta inválida' using errcode='23514'; end if;
  insert into public.matching_runs(demand_id,source,revision,policy,reason,status,snapshot,plan,input_window,created_by)
    values(p_demand_id,'MANUAL',p_revision,'distance-capacity-kg-v1','Cálculo manual',
      case when rev<>p_revision then 'OBSOLETE' when jsonb_array_length(p_plan->'lines')=0 then 'NO_COVERAGE' else 'PENDING' end,
      p_snapshot,p_plan,p_plan->'window',auth.uid()) returning id into run_id;
  return run_id;
end $$;

create function public.review_matching_run(p_run_id uuid,p_decision text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r public.matching_runs; rev bigint; result_id uuid; entries jsonb; failure text;
begin
  if not private.is_matching_admin() then raise exception 'Acceso denegado' using errcode='42501'; end if;
  if p_decision not in ('APPROVE','REJECT') then raise exception 'Decisión inválida'; end if;
  select * into r from public.matching_runs where id=p_run_id for update;
  if not found then raise exception 'Propuesta inexistente'; end if;
  if r.status='CONFIRMED' then return jsonb_build_object('planId',r.confirmed_plan_id); end if;
  if r.status<>'PENDING' then return jsonb_build_object('error','Esta propuesta ya no está pendiente de aprobación.'); end if;
  if p_decision='REJECT' then
    update public.matching_runs set status='REJECTED',reviewed_by=auth.uid(),reviewed_at=clock_timestamp() where id=r.id;
    return jsonb_build_object('rejected',true);
  end if;
  select revision into rev from public.matching_automation_state where id;
  if rev<>r.revision then
    update public.matching_runs set status='OBSOLETE' where id=r.id;
    perform private.enqueue_matching('Propuesta obsoleta',false);
    return jsonb_build_object('error','Los datos cambiaron. Se solicitó un nuevo cálculo; revisa la nueva propuesta.');
  end if;
  select jsonb_agg(jsonb_build_object('offerId',v->>'offerId','demandItemId',v->>'demandItemId',
    'hubId',v->'hub'->>'id','quantity',v->'quantity','unitPrice',v->'unitPrice',
    'pickupSiteId',v->'pickup'->>'id','deliverySiteId',v->'delivery'->>'id','route',v->'journey'))
    into entries from jsonb_array_elements(r.plan->'lines') v;
  begin
    result_id:=public.confirm_matching_plan(r.id,entries,(r.plan->'window'->>'arrivalAt')::timestamptz,(r.plan->'window'->>'departureAt')::timestamptz);
  exception when sqlstate '22023' or sqlstate '23514' then
    get stacked diagnostics failure=MESSAGE_TEXT;
    update public.matching_runs set status='OBSOLETE',error=failure where id=r.id;
    perform private.enqueue_matching('Confirmación requiere recálculo',false);
    return jsonb_build_object('error',failure);
  end;
  update public.matching_runs set status='CONFIRMED',confirmed_plan_id=result_id,reviewed_by=auth.uid(),reviewed_at=clock_timestamp() where id=r.id;
  return jsonb_build_object('planId',result_id);
end $$;

create function public.request_matching_recalculation() returns void
language plpgsql security definer set search_path='' as $$
begin
  if not private.is_matching_admin() then raise exception 'Acceso denegado' using errcode='42501'; end if;
  perform private.enqueue_matching('Recálculo solicitado por administrador',true);
end $$;

-- Periodic recovery only expires actionable proposals; it does not redo rejected
-- proposals every polling tick or accumulate identical successful runs.
create function public.reconcile_matching_jobs() returns void
language plpgsql security definer set search_path='' as $$
begin
  update public.matching_runs set status='OBSOLETE',error='La ventana de ingreso venció'
    where status='PENDING' and (plan->'window'->>'arrivalAt')::timestamptz<=clock_timestamp();
  insert into public.matching_jobs(demand_id,desired_revision,reason)
    select d.id,s.revision,'Revisión periódica' from public.demands d cross join public.matching_automation_state s
    where d.status='OPEN' on conflict(demand_id) do nothing;
end $$;

revoke all on function private.enqueue_matching(text,boolean),private.matching_changed(),private.matching_snapshot_data(timestamptz,timestamptz) from public,anon,authenticated,service_role;
revoke all on function public.claim_matching_job(),public.complete_matching_job(uuid,jsonb,text,boolean),public.reconcile_matching_jobs() from public,anon,authenticated;
grant execute on function public.claim_matching_job(),public.complete_matching_job(uuid,jsonb,text,boolean),public.reconcile_matching_jobs() to service_role;
revoke all on function public.save_manual_matching_run(uuid,bigint,jsonb,jsonb),public.review_matching_run(uuid,text),public.request_matching_recalculation() from public,anon,service_role;
grant execute on function public.save_manual_matching_run(uuid,bigint,jsonb,jsonb),public.review_matching_run(uuid,text),public.request_matching_recalculation() to authenticated;
select private.enqueue_matching('Inicio de automatización',false);
