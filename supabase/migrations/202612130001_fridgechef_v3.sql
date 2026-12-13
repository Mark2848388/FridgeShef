-- FridgeChef 3.0 catalog and user data schema.
-- Safe to apply alongside the existing local SharedPreferences data.
create extension if not exists pgcrypto;

create table if not exists public.cities (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  country_code text not null default 'RU',
  created_at timestamptz not null default now()
);

create table if not exists public.stores (
  id uuid primary key default gen_random_uuid(),
  city_id uuid not null references public.cities(id) on delete cascade,
  external_id text,
  name text not null,
  chain text not null,
  created_at timestamptz not null default now(),
  unique(city_id, external_id)
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  external_id text unique,
  name text not null,
  brand text,
  pack_value numeric,
  pack_unit text,
  category text,
  image_url text,
  source_url text,
  source text not null default 'unknown',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.product_barcodes (
  barcode text primary key,
  product_id uuid not null references public.products(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.product_images (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  image_url text not null,
  source text not null,
  license text,
  is_primary boolean not null default false,
  created_at timestamptz not null default now(),
  unique(product_id, image_url)
);

create table if not exists public.price_observations (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  store_id uuid references public.stores(id) on delete set null,
  city_id uuid not null references public.cities(id) on delete cascade,
  price numeric(12,2) not null check(price > 0),
  currency text not null default 'RUB',
  unit_price numeric(12,4),
  unit text,
  observed_on date not null,
  source text not null,
  source_url text,
  created_at timestamptz not null default now(),
  unique(product_id, store_id, city_id, observed_on, source)
);

create table if not exists public.shopping_lists (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null default 'Покупки',
  city_id uuid references public.cities(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.shopping_list_items (
  id uuid primary key default gen_random_uuid(),
  list_id uuid not null references public.shopping_lists(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  item_name text not null,
  quantity numeric,
  unit text,
  is_done boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.scan_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  barcode text not null,
  product_id uuid references public.products(id) on delete set null,
  scanned_at timestamptz not null default now()
);

create table if not exists public.recipes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade,
  title text not null,
  recipe_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.recipe_ingredients (
  id uuid primary key default gen_random_uuid(),
  recipe_id uuid not null references public.recipes(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  ingredient_name text not null,
  quantity numeric,
  unit text
);

create table if not exists public.user_favorites (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  recipe_id uuid references public.recipes(id) on delete cascade,
  product_id uuid references public.products(id) on delete cascade,
  created_at timestamptz not null default now(),
  check ((recipe_id is not null)::int + (product_id is not null)::int = 1)
);

create table if not exists public.price_update_logs (
  id uuid primary key default gen_random_uuid(),
  city_id uuid references public.cities(id) on delete set null,
  source text not null,
  status text not null,
  imported_products integer not null default 0,
  imported_prices integer not null default 0,
  message text,
  started_at timestamptz not null default now(),
  finished_at timestamptz
);

create index if not exists idx_price_city_product_date
  on public.price_observations(city_id, product_id, observed_on desc);
create index if not exists idx_products_name on public.products using gin(to_tsvector('simple', name));
create index if not exists idx_products_brand on public.products(brand);
create index if not exists idx_barcodes_product on public.product_barcodes(product_id);
create index if not exists idx_shopping_user on public.shopping_lists(user_id, updated_at desc);
create index if not exists idx_scan_history_user on public.scan_history(user_id, scanned_at desc);
create index if not exists idx_recipes_user on public.recipes(user_id, created_at desc);

alter table public.cities enable row level security;
alter table public.stores enable row level security;
alter table public.products enable row level security;
alter table public.product_barcodes enable row level security;
alter table public.product_images enable row level security;
alter table public.price_observations enable row level security;
alter table public.shopping_lists enable row level security;
alter table public.shopping_list_items enable row level security;
alter table public.scan_history enable row level security;
alter table public.recipes enable row level security;
alter table public.recipe_ingredients enable row level security;
alter table public.user_favorites enable row level security;
alter table public.price_update_logs enable row level security;

-- Public catalog is read-only to clients; ingestion uses server-side service credentials.
do $$ declare t text; begin
  foreach t in array array['cities','stores','products','product_barcodes','product_images','price_observations'] loop
    execute format('drop policy if exists "public read %s" on public.%I', t, t);
    execute format('create policy "public read %s" on public.%I for select to anon, authenticated using (true)', t, t);
  end loop;
end $$;

create policy "users own lists" on public.shopping_lists for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "items belong to own list" on public.shopping_list_items for all to authenticated
  using (exists(select 1 from public.shopping_lists l where l.id=list_id and l.user_id=(select auth.uid())))
  with check (exists(select 1 from public.shopping_lists l where l.id=list_id and l.user_id=(select auth.uid())));
create policy "users own scans" on public.scan_history for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "public recipes or own recipes" on public.recipes for select to authenticated
  using (user_id is null or user_id=(select auth.uid()));
create policy "users manage own recipes" on public.recipes for insert to authenticated
  with check ((select auth.uid()) = user_id);
create policy "users update own recipes" on public.recipes for update to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "users delete own recipes" on public.recipes for delete to authenticated
  using ((select auth.uid()) = user_id);
create policy "ingredients of visible recipes" on public.recipe_ingredients for select to authenticated
  using (exists(select 1 from public.recipes r where r.id=recipe_id and (r.user_id is null or r.user_id=(select auth.uid()))));
create policy "favorites own" on public.user_favorites for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "logs admin only" on public.price_update_logs for select to authenticated
  using (false);

grant select on public.cities, public.stores, public.products, public.product_barcodes,
  public.product_images, public.price_observations to anon, authenticated;
grant all on public.cities, public.stores, public.products, public.product_barcodes,
  public.product_images, public.price_observations, public.price_update_logs to service_role;
grant select, insert, update, delete on public.shopping_lists, public.shopping_list_items,
  public.scan_history, public.recipes, public.recipe_ingredients, public.user_favorites to authenticated;
grant all on public.shopping_lists, public.shopping_list_items, public.scan_history,
  public.recipes, public.recipe_ingredients, public.user_favorites, public.price_update_logs to service_role;
