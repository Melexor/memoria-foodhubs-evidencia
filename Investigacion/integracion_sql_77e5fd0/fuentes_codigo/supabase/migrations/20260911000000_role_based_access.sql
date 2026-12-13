-- The authenticated organization type is the source of truth for profile access.
-- profile.role remains the user's role inside their own organization.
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

drop policy if exists "members view own or active offer organizations" on public.organizations;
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

drop policy if exists "members view own demands" on public.demands;
drop policy if exists "members create own demands" on public.demands;
drop policy if exists "members update own demands" on public.demands;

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

drop policy if exists "members view demand items" on public.demand_items;
drop policy if exists "members create demand items" on public.demand_items;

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

drop policy if exists "authenticated view active offers" on public.offers;
drop policy if exists "producers create own offers" on public.offers;
drop policy if exists "members update own offers" on public.offers;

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
