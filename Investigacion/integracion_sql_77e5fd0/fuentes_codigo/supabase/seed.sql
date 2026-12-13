-- Demo credentials use password123 for every profile type.
insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at, confirmation_token, recovery_token, email_change_token_new, email_change, phone_change, raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
values
 ('11111111-1111-1111-1111-111111111111', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'buyer@demo.cl', crypt('password123', gen_salt('bf')), now(), '', '', '', '', '', '{"provider":"email","providers":["email"]}', '{}', now(), now()),
 ('22222222-2222-2222-2222-222222222222', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'producer@paine.cl', crypt('password123', gen_salt('bf')), now(), '', '', '', '', '', '{"provider":"email","providers":["email"]}', '{}', now(), now()),
 ('33333333-3333-3333-3333-333333333333', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'producer@melipilla.cl', crypt('password123', gen_salt('bf')), now(), '', '', '', '', '', '{"provider":"email","providers":["email"]}', '{}', now(), now()),
 ('44444444-4444-4444-4444-444444444444', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'foodhub@demo.cl', crypt('password123', gen_salt('bf')), now(), '', '', '', '', '', '{"provider":"email","providers":["email"]}', '{}', now(), now())
on conflict (id) do nothing;

insert into auth.identities (id, user_id, identity_data, provider, provider_id, created_at, updated_at)
select id, id, jsonb_build_object('sub', id::text, 'email', email), 'email', id::text, now(), now() from auth.users where id in ('11111111-1111-1111-1111-111111111111','22222222-2222-2222-2222-222222222222','33333333-3333-3333-3333-333333333333','44444444-4444-4444-4444-444444444444') on conflict do nothing;

insert into public.organizations (id, name, type) values
 ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Concesionaria Demo', 'CONCESSIONAIRE'),
 ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'Agrícola Paine', 'PRODUCER'),
 ('cccccccc-cccc-cccc-cccc-cccccccccccc', 'Agrícola Melipilla', 'PRODUCER'),
 ('dddddddd-dddd-dddd-dddd-dddddddddddd', 'Food Hub San Bernardo', 'FOOD_HUB');
insert into public.profiles (id, organization_id, name, role) values
 ('11111111-1111-1111-1111-111111111111', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Comprador Demo', 'ADMIN'),
 ('22222222-2222-2222-2222-222222222222', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'Productora Paine', 'ADMIN'),
 ('33333333-3333-3333-3333-333333333333', 'cccccccc-cccc-cccc-cccc-cccccccccccc', 'Productor Melipilla', 'ADMIN'),
 ('44444444-4444-4444-4444-444444444444', 'dddddddd-dddd-dddd-dddd-dddddddddddd', 'Encargada de recepción', 'ADMIN');
insert into public.products (id, name, unit, category) values
 ('10000000-0000-0000-0000-000000000001', 'Papa', 'kg', 'Hortalizas'),
 ('10000000-0000-0000-0000-000000000002', 'Tomate', 'kg', 'Hortalizas'),
 ('10000000-0000-0000-0000-000000000003', 'Lechuga', 'unit', 'Hortalizas'),
 ('10000000-0000-0000-0000-000000000004', 'Zanahoria', 'kg', 'Hortalizas');
insert into public.demands (id, organization_id, delivery_date, delivery_location, status, created_by) values
 ('e0000000-0000-0000-0000-000000000001', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', current_date + 21, 'San Bernardo', 'OPEN', '11111111-1111-1111-1111-111111111111');
insert into public.demand_items (demand_id, product_id, quantity) values ('e0000000-0000-0000-0000-000000000001', '10000000-0000-0000-0000-000000000001', 1000);
insert into public.offers (organization_id, product_id, quantity, price, available_from, available_until, location, created_by) values
 ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', '10000000-0000-0000-0000-000000000001', 700, 500, current_date, current_date + 60, 'Paine', '22222222-2222-2222-2222-222222222222'),
 ('cccccccc-cccc-cccc-cccc-cccccccccccc', '10000000-0000-0000-0000-000000000001', 500, 550, current_date, current_date + 60, 'Melipilla', '33333333-3333-3333-3333-333333333333');
