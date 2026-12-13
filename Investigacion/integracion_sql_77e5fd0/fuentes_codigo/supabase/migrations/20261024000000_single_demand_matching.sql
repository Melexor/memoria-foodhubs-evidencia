-- Historical multi-demand plans remain readable. New confirmations may contain
-- several products/producers/hubs, but must belong to exactly one demand.
create function private.enforce_single_demand_plan() returns trigger
language plpgsql security definer set search_path = '' as $$
declare current_demand uuid;
begin
  perform 1 from public.matching_plans where id = new.plan_id for update;
  select demand_id into current_demand from public.demand_items where id = new.demand_item_id;
  if exists(select 1 from public.matching_assignments a
    join public.demand_items i on i.id = a.demand_item_id
    where a.plan_id = new.plan_id and i.demand_id <> current_demand) then
    raise exception 'Cada plan debe corresponder a una sola demanda' using errcode = '23514';
  end if;
  return new;
end
$$;
create trigger matching_single_demand before insert on public.matching_assignments
  for each row execute function private.enforce_single_demand_plan();
revoke all on function private.enforce_single_demand_plan() from public, anon, authenticated;
