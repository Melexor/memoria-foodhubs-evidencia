-- Local demonstration account only. Applied after seed.sql, which creates its
-- organization. Can also be run independently on an existing local database.
begin;

insert into auth.users (
  id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
  confirmation_token, recovery_token, email_change_token_new, email_change,
  phone_change, raw_app_meta_data, raw_user_meta_data, created_at, updated_at
)
values (
  '55555555-5555-5555-5555-555555555555',
  '00000000-0000-0000-0000-000000000000',
  'authenticated', 'authenticated', 'admin@demo.cl',
  crypt('password123', gen_salt('bf')), now(),
  '', '', '', '', '', '{"provider":"email","providers":["email"]}', '{}', now(), now()
)
on conflict (id) do nothing;

insert into auth.identities (
  id, user_id, identity_data, provider, provider_id, created_at, updated_at
)
values (
  '55555555-5555-5555-5555-555555555555',
  '55555555-5555-5555-5555-555555555555',
  '{"sub":"55555555-5555-5555-5555-555555555555","email":"admin@demo.cl"}',
  'email', '55555555-5555-5555-5555-555555555555', now(), now()
)
on conflict do nothing;

-- The account keeps an organization context under the current multi-tenant
-- model. Only platform_role controls access to the platform administration UI.
insert into public.profiles (id, organization_id, name, role, platform_role)
values (
  '55555555-5555-5555-5555-555555555555',
  'dddddddd-dddd-dddd-dddd-dddddddddddd',
  'Administrador de plataforma', 'MEMBER', 'ADMIN'
)
on conflict (id) do nothing;

commit;
