-- A matched active offer is visible to authenticated users. Its producer name
-- must be visible too, otherwise the offer cannot be identified in the UI.
drop policy if exists "members view own organization" on public.organizations;
drop policy if exists "members view own or active offer organizations" on public.organizations;

create policy "members view own or active offer organizations"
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
