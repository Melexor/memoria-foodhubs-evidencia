-- Platform privileges are separate from ADMIN/MEMBER inside an organization.
create type public.platform_role as enum ('USER', 'ADMIN');

alter table public.profiles
  add column platform_role public.platform_role not null default 'USER';

-- Profile provisioning and privilege changes are trusted server/DB operations.
-- The browser must never be able to grant itself a platform role.
revoke insert, update on public.profiles from anon, authenticated;

comment on column public.profiles.platform_role is
  'Platform-level privileges. Organization ADMIN does not grant platform access.';
