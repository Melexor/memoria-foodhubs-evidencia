-- Keep the organization model limited to concessionaires, producers and hubs.
-- This migration also normalizes databases that already received an older model.

do $$
declare
  policy_record record;
begin
  for policy_record in
    select schemaname, tablename, policyname
    from pg_policies
    where schemaname = 'public'
      and tablename in ('organizations', 'demands', 'demand_items', 'offers')
  loop
    execute format(
      'drop policy %I on %I.%I',
      policy_record.policyname,
      policy_record.schemaname,
      policy_record.tablename
    );
  end loop;
end
$$;

drop function if exists public.current_organization_type();

create temporary table legacy_organization_ids (
  id uuid primary key
) on commit drop;

insert into legacy_organization_ids (id)
select id
from public.organizations
where type::text not in ('CONCESSIONAIRE', 'PRODUCER', 'FOOD_HUB');

create temporary table legacy_profile_ids (
  id uuid primary key
) on commit drop;

insert into legacy_profile_ids (id)
select id
from public.profiles
where organization_id in (select id from legacy_organization_ids);

delete from public.demand_items
where demand_id in (
  select id
  from public.demands
  where organization_id in (select id from legacy_organization_ids)
);

delete from public.demands
where organization_id in (select id from legacy_organization_ids);

delete from public.offers
where organization_id in (select id from legacy_organization_ids);

delete from auth.users
where id in (select id from legacy_profile_ids);

delete from public.profiles
where organization_id in (select id from legacy_organization_ids);

delete from public.organizations
where id in (select id from legacy_organization_ids);

do $$
begin
  if exists (
    select 1
    from pg_enum
    join pg_type on pg_type.oid = pg_enum.enumtypid
    join pg_namespace on pg_namespace.oid = pg_type.typnamespace
    where pg_namespace.nspname = 'public'
      and pg_type.typname = 'organization_type'
      and pg_enum.enumlabel not in ('CONCESSIONAIRE', 'PRODUCER', 'FOOD_HUB')
  ) then
    create type public.organization_type_v2 as enum (
      'CONCESSIONAIRE',
      'PRODUCER',
      'FOOD_HUB'
    );

    alter table public.organizations
      alter column type type public.organization_type_v2
      using type::text::public.organization_type_v2;

    drop type public.organization_type;
    alter type public.organization_type_v2 rename to organization_type;
  end if;
end
$$;

create or replace function public.current_organization_type()
returns public.organization_type
language sql
stable
security definer
set search_path = public
as $$
  select organizations.type
  from public.profiles
  join public.organizations on organizations.id = profiles.organization_id
  where profiles.id = auth.uid()
$$;

grant execute on function public.current_organization_type() to authenticated;

create policy "members view relevant organizations"
on public.organizations
for select
to authenticated
using (
  id = public.current_organization_id()
  or exists (
    select 1
    from public.offers
    where offers.organization_id = organizations.id
      and offers.status = 'ACTIVE'
  )
);

create policy "concessionaires view own demands"
on public.demands
for select
to authenticated
using (organization_id = public.current_organization_id());

create policy "concessionaires create own demands"
on public.demands
for insert
to authenticated
with check (
  public.current_organization_type() = 'CONCESSIONAIRE'
  and organization_id = public.current_organization_id()
  and created_by = auth.uid()
);

create policy "concessionaires update own demands"
on public.demands
for update
to authenticated
using (
  public.current_organization_type() = 'CONCESSIONAIRE'
  and organization_id = public.current_organization_id()
)
with check (
  public.current_organization_type() = 'CONCESSIONAIRE'
  and organization_id = public.current_organization_id()
);

create policy "concessionaires view own demand items"
on public.demand_items
for select
to authenticated
using (
  exists (
    select 1
    from public.demands
    where demands.id = demand_items.demand_id
      and demands.organization_id = public.current_organization_id()
  )
);

create policy "concessionaires create own demand items"
on public.demand_items
for insert
to authenticated
with check (
  public.current_organization_type() = 'CONCESSIONAIRE'
  and exists (
    select 1
    from public.demands
    where demands.id = demand_items.demand_id
      and demands.organization_id = public.current_organization_id()
  )
);

create policy "members view relevant offers"
on public.offers
for select
to authenticated
using (
  status = 'ACTIVE'
  or organization_id = public.current_organization_id()
);

create policy "producers create own offers"
on public.offers
for insert
to authenticated
with check (
  public.current_organization_type() = 'PRODUCER'
  and organization_id = public.current_organization_id()
  and created_by = auth.uid()
);

create policy "producers update own offers"
on public.offers
for update
to authenticated
using (
  public.current_organization_type() = 'PRODUCER'
  and organization_id = public.current_organization_id()
)
with check (
  public.current_organization_type() = 'PRODUCER'
  and organization_id = public.current_organization_id()
);
