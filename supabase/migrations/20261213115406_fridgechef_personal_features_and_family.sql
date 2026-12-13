-- FridgeChef 4.0: account sync, family groups, nutrition, collections and budget.
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.family_groups (
  id uuid primary key default gen_random_uuid(),
  name text not null default 'Моя семья',
  invite_code text not null unique default upper(substr(encode(gen_random_bytes(8),'hex'),1,10)),
  owner_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create table if not exists public.family_members (
  group_id uuid not null references public.family_groups(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check(role in ('owner','member')),
  joined_at timestamptz not null default now(),
  primary key(group_id,user_id)
);
alter table public.shopping_lists add column if not exists family_group_id uuid references public.family_groups(id) on delete cascade;
create table if not exists public.fridge_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  family_group_id uuid references public.family_groups(id) on delete cascade,
  client_key text,
  name text not null,
  quantity text not null default '',
  barcode text,
  expires_at date,
  product_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.meal_plans (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null default 'Рацион',
  starts_on date not null default current_date,
  days integer not null default 7 check(days between 1 and 30),
  plan_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.nutrition_entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  entry_date date not null default current_date,
  meal_type text not null default 'other',
  title text not null,
  kcal numeric(10,2) not null default 0,
  protein numeric(10,2) not null default 0,
  fat numeric(10,2) not null default 0,
  carbs numeric(10,2) not null default 0,
  created_at timestamptz not null default now()
);
create table if not exists public.recipe_collections (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  created_at timestamptz not null default now()
);
create table if not exists public.collection_recipes (
  collection_id uuid not null references public.recipe_collections(id) on delete cascade,
  recipe_id uuid not null references public.recipes(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(collection_id,recipe_id)
);
create table if not exists public.kitchen_expenses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  amount numeric(12,2) not null check(amount >= 0),
  category text not null default 'Продукты',
  spent_on date not null default current_date,
  created_at timestamptz not null default now()
);
create table if not exists public.cooking_history (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  recipe_title text not null,
  servings integer not null default 1,
  cooked_at timestamptz not null default now(),
  consumed_items jsonb not null default '[]'::jsonb
);
alter table public.shopping_list_items add column if not exists client_key text;

create index if not exists idx_fridge_user on public.fridge_items(user_id,expires_at);
create unique index if not exists idx_fridge_user_client_key on public.fridge_items(user_id,client_key);
create index if not exists idx_meal_plans_user on public.meal_plans(user_id,starts_on desc);
create unique index if not exists idx_meal_plans_owner_title_start on public.meal_plans(user_id,title,starts_on);
create index if not exists idx_nutrition_user_date on public.nutrition_entries(user_id,entry_date desc);
create index if not exists idx_expenses_user_date on public.kitchen_expenses(user_id,spent_on desc);
create index if not exists idx_family_members_user on public.family_members(user_id,group_id);
create unique index if not exists idx_recipe_collections_owner_title on public.recipe_collections(user_id,title);
create unique index if not exists idx_shopping_items_client_key on public.shopping_list_items(list_id,client_key);

alter table public.profiles enable row level security;
alter table public.family_groups enable row level security;
alter table public.family_members enable row level security;
alter table public.fridge_items enable row level security;
alter table public.meal_plans enable row level security;
alter table public.nutrition_entries enable row level security;
alter table public.recipe_collections enable row level security;
alter table public.collection_recipes enable row level security;
alter table public.kitchen_expenses enable row level security;
alter table public.cooking_history enable row level security;

drop policy if exists "profile self select" on public.profiles;
create policy "profile self select" on public.profiles for select to authenticated using ((select auth.uid())=id);
drop policy if exists "profile self insert" on public.profiles;
create policy "profile self insert" on public.profiles for insert to authenticated with check ((select auth.uid())=id);
drop policy if exists "profile self update" on public.profiles;
create policy "profile self update" on public.profiles for update to authenticated using ((select auth.uid())=id) with check ((select auth.uid())=id);

drop policy if exists "family group members read" on public.family_groups;
drop policy if exists "family group owner or member read" on public.family_groups;
create policy "family group owner or member read" on public.family_groups for select to authenticated using (
  owner_id=(select auth.uid()) or id in(select group_id from public.family_members where user_id=(select auth.uid()))
);
drop policy if exists "family group owner insert" on public.family_groups;
create policy "family group owner insert" on public.family_groups for insert to authenticated with check(owner_id=(select auth.uid()));
drop policy if exists "family group owner update" on public.family_groups;
create policy "family group owner update" on public.family_groups for update to authenticated using(owner_id=(select auth.uid())) with check(owner_id=(select auth.uid()));
drop policy if exists "family group owner delete" on public.family_groups;
create policy "family group owner delete" on public.family_groups for delete to authenticated using(owner_id=(select auth.uid()));

drop policy if exists "family members read group" on public.family_members;
drop policy if exists "family members self read" on public.family_members;
create policy "family members self read" on public.family_members for select to authenticated using(user_id=(select auth.uid()));
drop policy if exists "family members self join" on public.family_members;
drop policy if exists "family members insert self" on public.family_members;
drop policy if exists "family owner adds self" on public.family_members;
create policy "family owner adds self" on public.family_members for insert to authenticated with check (
  user_id=(select auth.uid()) and exists(select 1 from public.family_groups fg where fg.id=group_id and fg.owner_id=(select auth.uid()))
);
drop policy if exists "family owner remove members" on public.family_members;
drop policy if exists "family members self delete" on public.family_members;
create policy "family members self delete" on public.family_members for delete to authenticated using(user_id=(select auth.uid()));

drop policy if exists "fridge own rows" on public.fridge_items;
create policy "fridge own rows" on public.fridge_items for all to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
drop policy if exists "meal plans own rows" on public.meal_plans;
create policy "meal plans own rows" on public.meal_plans for all to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
drop policy if exists "nutrition own rows" on public.nutrition_entries;
create policy "nutrition own rows" on public.nutrition_entries for all to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
drop policy if exists "collections own rows" on public.recipe_collections;
create policy "collections own rows" on public.recipe_collections for all to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
drop policy if exists "collection recipes own" on public.collection_recipes;
create policy "collection recipes own" on public.collection_recipes for all to authenticated using(exists(select 1 from public.recipe_collections c where c.id=collection_id and c.user_id=(select auth.uid()))) with check(exists(select 1 from public.recipe_collections c where c.id=collection_id and c.user_id=(select auth.uid())));
drop policy if exists "expenses own rows" on public.kitchen_expenses;
create policy "expenses own rows" on public.kitchen_expenses for all to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
drop policy if exists "cooking history own rows" on public.cooking_history;
create policy "cooking history own rows" on public.cooking_history for all to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));

drop policy if exists "family shopping list access" on public.shopping_lists;
create policy "family shopping list access" on public.shopping_lists for all to authenticated using(
  family_group_id is not null and exists(select 1 from public.family_members fm where fm.group_id=family_group_id and fm.user_id=(select auth.uid()))
) with check(
  family_group_id is not null and exists(select 1 from public.family_members fm where fm.group_id=family_group_id and fm.user_id=(select auth.uid()))
);
drop policy if exists "family shopping item access" on public.shopping_list_items;
create policy "family shopping item access" on public.shopping_list_items for all to authenticated using(
  exists(select 1 from public.shopping_lists l where l.id=list_id and l.family_group_id is not null)
) with check(
  exists(select 1 from public.shopping_lists l where l.id=list_id and l.family_group_id is not null)
);

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
create or replace function private.join_family_by_code(invite_code_input text)
returns void language plpgsql security definer set search_path = '' as $$
declare group_row public.family_groups%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into group_row from public.family_groups where invite_code=upper(trim(invite_code_input)) limit 1;
  if group_row.id is null then raise exception 'Invalid invitation code'; end if;
  insert into public.family_members(group_id,user_id,role) values(group_row.id,auth.uid(),'member') on conflict(group_id,user_id) do nothing;
end; $$;
revoke all on function private.join_family_by_code(text) from public;
grant usage on schema private to authenticated;
grant execute on function private.join_family_by_code(text) to authenticated;
create or replace function public.join_family_by_code(invite_code_input text)
returns void language sql security invoker set search_path = '' as $$ select private.join_family_by_code(invite_code_input); $$;
revoke all on function public.join_family_by_code(text) from public,anon;
grant execute on function public.join_family_by_code(text) to authenticated;

grant select,insert,update on public.profiles to authenticated;
grant select,insert,update,delete on public.family_groups,public.family_members,public.fridge_items,public.meal_plans,public.nutrition_entries,public.recipe_collections,public.collection_recipes,public.kitchen_expenses,public.cooking_history to authenticated;
grant select,insert,update,delete on public.shopping_lists,public.shopping_list_items to authenticated;

-- Final policy consolidation and idempotent client sync keys.
drop policy if exists "family member self join" on public.family_members;
drop policy if exists "family members self join" on public.family_members;
drop policy if exists "family members insert self" on public.family_members;
drop policy if exists "users own lists" on public.shopping_lists;
drop policy if exists "family shopping list access" on public.shopping_lists;
create policy "shopping list owner or family" on public.shopping_lists for all to authenticated
using ((family_group_id is null and user_id=(select auth.uid())) or (family_group_id is not null and exists(select 1 from public.family_members fm where fm.group_id=family_group_id and fm.user_id=(select auth.uid()))))
with check ((family_group_id is null and user_id=(select auth.uid())) or (family_group_id is not null and exists(select 1 from public.family_members fm where fm.group_id=family_group_id and fm.user_id=(select auth.uid()))));
drop policy if exists "items belong to own list" on public.shopping_list_items;
drop policy if exists "family shopping item access" on public.shopping_list_items;
create policy "shopping list items visible to list members" on public.shopping_list_items for all to authenticated
using (exists(select 1 from public.shopping_lists l where l.id=list_id))
with check (exists(select 1 from public.shopping_lists l where l.id=list_id));

alter table public.nutrition_entries add column if not exists client_key text;
alter table public.kitchen_expenses add column if not exists client_key text;
create unique index if not exists idx_nutrition_client_key on public.nutrition_entries(user_id,client_key);
create unique index if not exists idx_expenses_client_key on public.kitchen_expenses(user_id,client_key);
grant all on public.profiles,public.family_groups,public.family_members,public.fridge_items,public.meal_plans,public.nutrition_entries,public.recipe_collections,public.collection_recipes,public.kitchen_expenses,public.cooking_history to service_role;
