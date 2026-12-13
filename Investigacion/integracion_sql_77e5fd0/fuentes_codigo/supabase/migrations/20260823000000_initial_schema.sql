create extension if not exists pgcrypto;
create extension if not exists postgis;

create type public.organization_type as enum ('CONCESSIONAIRE', 'PRODUCER', 'FOOD_HUB');
create type public.profile_role as enum ('ADMIN', 'MEMBER');
create type public.demand_status as enum ('DRAFT', 'OPEN', 'CLOSED', 'CANCELLED');
create type public.offer_status as enum ('ACTIVE', 'PAUSED', 'EXPIRED');

create table public.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  type public.organization_type not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  organization_id uuid not null references public.organizations(id) on delete restrict,
  name text not null,
  role public.profile_role not null default 'MEMBER',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  unit text not null check (unit in ('kg', 'unit', 'box')),
  category text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.demands (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  delivery_date date not null,
  delivery_location text not null,
  status public.demand_status not null default 'OPEN',
  created_by uuid not null references public.profiles(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.demand_items (
  id uuid primary key default gen_random_uuid(),
  demand_id uuid not null references public.demands(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete restrict,
  quantity numeric(12,2) not null check (quantity > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.offers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete restrict,
  product_id uuid not null references public.products(id) on delete restrict,
  quantity numeric(12,2) not null check (quantity > 0),
  price numeric(12,2) not null check (price >= 0),
  available_from date not null,
  available_until date not null,
  location text not null,
  status public.offer_status not null default 'ACTIVE',
  created_by uuid not null references public.profiles(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (available_until >= available_from)
);

create index demands_organization_id_idx on public.demands(organization_id);
create index demand_items_demand_id_idx on public.demand_items(demand_id);
create index offers_product_dates_idx on public.offers(product_id, available_from, available_until);

create or replace function public.set_updated_at() returns trigger language plpgsql as $$ begin new.updated_at = now(); return new; end; $$;
create trigger organizations_updated_at before update on public.organizations for each row execute function public.set_updated_at();
create trigger profiles_updated_at before update on public.profiles for each row execute function public.set_updated_at();
create trigger products_updated_at before update on public.products for each row execute function public.set_updated_at();
create trigger demands_updated_at before update on public.demands for each row execute function public.set_updated_at();
create trigger demand_items_updated_at before update on public.demand_items for each row execute function public.set_updated_at();
create trigger offers_updated_at before update on public.offers for each row execute function public.set_updated_at();

create or replace function public.current_organization_id() returns uuid language sql stable security definer set search_path = public as $$ select organization_id from public.profiles where id = auth.uid() $$;
grant execute on function public.current_organization_id() to authenticated;

alter table public.organizations enable row level security;
alter table public.profiles enable row level security;
alter table public.products enable row level security;
alter table public.demands enable row level security;
alter table public.demand_items enable row level security;
alter table public.offers enable row level security;

create policy "members view own organization" on public.organizations for select to authenticated using (id = public.current_organization_id());
create policy "members view own profile" on public.profiles for select to authenticated using (id = auth.uid());
create policy "authenticated read products" on public.products for select to authenticated using (true);
create policy "members view own demands" on public.demands for select to authenticated using (organization_id = public.current_organization_id());
create policy "members create own demands" on public.demands for insert to authenticated with check (organization_id = public.current_organization_id() and created_by = auth.uid());
create policy "members update own demands" on public.demands for update to authenticated using (organization_id = public.current_organization_id()) with check (organization_id = public.current_organization_id());
create policy "members view demand items" on public.demand_items for select to authenticated using (exists (select 1 from public.demands d where d.id = demand_id and d.organization_id = public.current_organization_id()));
create policy "members create demand items" on public.demand_items for insert to authenticated with check (exists (select 1 from public.demands d where d.id = demand_id and d.organization_id = public.current_organization_id()));
create policy "authenticated view active offers" on public.offers for select to authenticated using (status = 'ACTIVE' or organization_id = public.current_organization_id());
create policy "producers create own offers" on public.offers for insert to authenticated with check (organization_id = public.current_organization_id() and created_by = auth.uid());
create policy "members update own offers" on public.offers for update to authenticated using (organization_id = public.current_organization_id()) with check (organization_id = public.current_organization_id());

-- RLS decides which rows a signed-in user can access; these grants allow the
-- Supabase API to reach the tables in the first place.
grant select, insert, update on public.organizations to authenticated;
grant select, insert, update on public.profiles to authenticated;
grant select on public.products to authenticated;
grant select, insert, update on public.demands to authenticated;
grant select, insert, update on public.demand_items to authenticated;
grant select, insert, update on public.offers to authenticated;
