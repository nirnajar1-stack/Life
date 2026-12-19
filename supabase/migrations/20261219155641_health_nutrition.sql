-- Health and nutrition schema for Phase 1.
-- No Auth user id and no seed data.
-- private schema already exists on Production; create it for a clean local database.
create schema if not exists private;
-- food_item_conversions.factor contract: to_amount = from_amount * factor.
-- Example: from_unit = unit, to_unit = gram, factor = 120 means 1 unit = 120 gram.

create or replace function public.health_set_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at = timezone('utc', now());
  return new;
end;
$$;

create table public.nutrition_targets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  effective_from date not null,
  calories_target numeric not null check (calories_target > 0),
  protein_target_g numeric not null check (protein_target_g > 0),
  carbs_target_g numeric not null check (carbs_target_g >= 0),
  fat_target_g numeric not null check (fat_target_g >= 0),
  fiber_target_g numeric not null check (fiber_target_g >= 0),
  created_at timestamptz not null default timezone('utc', now()),
  unique (user_id, effective_from)
);

create table public.food_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null,
  brand text,
  serving_amount numeric not null check (serving_amount > 0),
  serving_unit text not null check (serving_unit in ('unit', 'gram', 'ml', 'cup', 'slice', 'scoop')),
  calories numeric not null check (calories >= 0),
  protein_g numeric not null check (protein_g >= 0),
  carbs_g numeric not null check (carbs_g >= 0),
  fat_g numeric not null check (fat_g >= 0),
  fiber_g numeric not null check (fiber_g >= 0),
  sugar_g numeric check (sugar_g >= 0),
  sodium_mg numeric check (sodium_mg >= 0),
  source text not null default 'manual' check (source in ('manual', 'seed', 'ai_estimate')),
  is_verified boolean not null default false,
  is_favorite boolean not null default false,
  usage_count integer not null default 0 check (usage_count >= 0),
  last_used_at timestamptz,
  archived boolean not null default false,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  unique (user_id, id)
);

-- food_item_conversions.factor:
-- to_amount = from_amount * factor
-- Example: from_unit = unit, to_unit = gram, factor = 120
-- means 1 unit = 120 gram.
create table public.food_item_conversions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  food_item_id uuid not null,
  from_unit text not null check (from_unit in ('unit', 'gram', 'ml', 'cup', 'slice', 'scoop')),
  to_unit text not null check (to_unit in ('unit', 'gram', 'ml', 'cup', 'slice', 'scoop')),
  factor numeric not null check (factor > 0),
  unique (food_item_id, from_unit, to_unit),
  foreign key (user_id, food_item_id)
    references public.food_items (user_id, id)
    on delete cascade
);

create table public.meal_packages (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null,
  meal_type text check (meal_type in ('breakfast', 'snack', 'lunch', 'dinner', 'other')),
  description text,
  is_favorite boolean not null default false,
  usage_count integer not null default 0 check (usage_count >= 0),
  last_used_at timestamptz,
  total_calories numeric not null default 0 check (total_calories >= 0),
  total_protein_g numeric not null default 0 check (total_protein_g >= 0),
  total_carbs_g numeric not null default 0 check (total_carbs_g >= 0),
  total_fat_g numeric not null default 0 check (total_fat_g >= 0),
  total_fiber_g numeric not null default 0 check (total_fiber_g >= 0),
  archived boolean not null default false,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  unique (user_id, id)
);

create table public.meal_package_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  package_id uuid not null,
  food_item_id uuid not null,
  quantity numeric not null check (quantity > 0),
  serving_amount numeric not null check (serving_amount > 0),
  serving_unit text not null check (serving_unit in ('unit', 'gram', 'ml', 'cup', 'slice', 'scoop')),
  sort_order integer not null default 0,
  foreign key (user_id, package_id)
    references public.meal_packages (user_id, id)
    on delete cascade,
  foreign key (user_id, food_item_id)
    references public.food_items (user_id, id)
    on delete restrict
);

create table public.food_aliases (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  alias text not null,
  alias_normalized text not null,
  target_type text not null check (target_type in ('food_item', 'meal_package')),
  food_item_id uuid,
  meal_package_id uuid,
  usage_count integer not null default 0 check (usage_count >= 0),
  last_used_at timestamptz,
  created_at timestamptz not null default timezone('utc', now()),
  unique (user_id, alias_normalized),
  check (
    (target_type = 'food_item' and food_item_id is not null and meal_package_id is null)
    or
    (target_type = 'meal_package' and meal_package_id is not null and food_item_id is null)
  ),
  foreign key (user_id, food_item_id)
    references public.food_items (user_id, id)
    on delete cascade,
  foreign key (user_id, meal_package_id)
    references public.meal_packages (user_id, id)
    on delete cascade
);

create table public.meal_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  eaten_at timestamptz not null,
  eaten_on date not null,
  meal_type text not null check (meal_type in ('breakfast', 'snack', 'lunch', 'dinner', 'other')),
  name text not null,
  source text not null check (source in ('manual', 'package', 'quick_add', 'telegram_text', 'telegram_image', 'agent')),
  package_id uuid,
  description text,
  photo_url text,
  total_calories numeric not null default 0 check (total_calories >= 0),
  total_protein_g numeric not null default 0 check (total_protein_g >= 0),
  total_carbs_g numeric not null default 0 check (total_carbs_g >= 0),
  total_fat_g numeric not null default 0 check (total_fat_g >= 0),
  total_fiber_g numeric not null default 0 check (total_fiber_g >= 0),
  confidence numeric check (confidence >= 0 and confidence <= 1),
  pattern_key text,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  unique (user_id, id),
  foreign key (user_id, package_id)
    references public.meal_packages (user_id, id)
    on delete set null (package_id)
);

create table public.meal_log_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  meal_log_id uuid not null,
  food_item_id uuid,
  name_snapshot text not null,
  quantity numeric not null check (quantity > 0),
  serving_amount numeric not null check (serving_amount > 0),
  serving_unit text not null check (serving_unit in ('unit', 'gram', 'ml', 'cup', 'slice', 'scoop')),
  calories numeric not null check (calories >= 0),
  protein_g numeric not null check (protein_g >= 0),
  carbs_g numeric not null check (carbs_g >= 0),
  fat_g numeric not null check (fat_g >= 0),
  fiber_g numeric not null check (fiber_g >= 0),
  estimated boolean not null default false,
  confidence numeric check (confidence >= 0 and confidence <= 1),
  created_at timestamptz not null default timezone('utc', now()),
  foreign key (user_id, meal_log_id)
    references public.meal_logs (user_id, id)
    on delete cascade,
  foreign key (user_id, food_item_id)
    references public.food_items (user_id, id)
    on delete set null (food_item_id)
);

create table public.meal_drafts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null,
  meal_type text check (meal_type in ('breakfast', 'snack', 'lunch', 'dinner', 'other')),
  eaten_at timestamptz not null default timezone('utc', now()),
  source text not null check (source in ('manual', 'package', 'quick_add', 'telegram_text', 'telegram_image', 'agent')),
  photo_url text,
  raw_text text,
  confidence numeric check (confidence >= 0 and confidence <= 1),
  matched_package_id uuid,
  status text not null default 'open' check (status in ('open', 'confirmed', 'discarded')),
  requires_confirmation boolean not null default true,
  telegram_chat_id text,
  telegram_message_id text,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  unique (user_id, id),
  foreign key (user_id, matched_package_id)
    references public.meal_packages (user_id, id)
    on delete set null (matched_package_id)
);

create table public.meal_draft_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  meal_draft_id uuid not null,
  food_item_id uuid,
  food_item_draft jsonb,
  name text not null,
  quantity numeric not null check (quantity > 0),
  serving_amount numeric not null check (serving_amount > 0),
  serving_unit text not null check (serving_unit in ('unit', 'gram', 'ml', 'cup', 'slice', 'scoop')),
  calories numeric not null default 0 check (calories >= 0),
  protein_g numeric not null default 0 check (protein_g >= 0),
  carbs_g numeric not null default 0 check (carbs_g >= 0),
  fat_g numeric not null default 0 check (fat_g >= 0),
  fiber_g numeric not null default 0 check (fiber_g >= 0),
  estimated boolean not null default false,
  confidence numeric check (confidence >= 0 and confidence <= 1),
  foreign key (user_id, meal_draft_id)
    references public.meal_drafts (user_id, id)
    on delete cascade,
  foreign key (user_id, food_item_id)
    references public.food_items (user_id, id)
    on delete set null (food_item_id)
);

create table public.meal_pattern_stats (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  pattern_key text not null,
  occurrence_count integer not null default 0 check (occurrence_count >= 0),
  last_eaten_at timestamptz,
  last_meal_log_id uuid,
  suggested_at timestamptz,
  dismissed boolean not null default false,
  unique (user_id, pattern_key),
  foreign key (user_id, last_meal_log_id)
    references public.meal_logs (user_id, id)
    on delete set null (last_meal_log_id)
);

create index nutrition_targets_user_from_idx on public.nutrition_targets (user_id, effective_from desc);
create index food_items_user_id_id_idx on public.food_items (user_id, id);
create index food_items_user_used_idx on public.food_items (user_id, archived, last_used_at desc);
create index food_item_conversions_owner_food_idx on public.food_item_conversions (user_id, food_item_id);
create index meal_packages_user_id_id_idx on public.meal_packages (user_id, id);
create index meal_packages_user_used_idx on public.meal_packages (user_id, archived, is_favorite, last_used_at desc);
create index meal_package_items_owner_package_idx on public.meal_package_items (user_id, package_id, sort_order);
create index meal_package_items_owner_food_idx on public.meal_package_items (user_id, food_item_id);
create index food_aliases_owner_food_idx on public.food_aliases (user_id, food_item_id);
create index food_aliases_owner_package_idx on public.food_aliases (user_id, meal_package_id);
create index meal_logs_user_day_idx on public.meal_logs (user_id, eaten_on, eaten_at);
create index meal_logs_owner_package_idx on public.meal_logs (user_id, package_id);
create index meal_log_items_owner_log_idx on public.meal_log_items (user_id, meal_log_id);
create index meal_log_items_owner_food_idx on public.meal_log_items (user_id, food_item_id);
create index meal_drafts_user_status_idx on public.meal_drafts (user_id, status, created_at desc);
create index meal_drafts_owner_package_idx on public.meal_drafts (user_id, matched_package_id);
create index meal_draft_items_owner_draft_idx on public.meal_draft_items (user_id, meal_draft_id);
create index meal_draft_items_owner_food_idx on public.meal_draft_items (user_id, food_item_id);
create index meal_pattern_stats_owner_log_idx on public.meal_pattern_stats (user_id, last_meal_log_id);

create trigger food_items_updated_at
before update on public.food_items
for each row execute function public.health_set_updated_at();

create trigger meal_packages_updated_at
before update on public.meal_packages
for each row execute function public.health_set_updated_at();

create trigger meal_logs_updated_at
before update on public.meal_logs
for each row execute function public.health_set_updated_at();

create trigger meal_drafts_updated_at
before update on public.meal_drafts
for each row execute function public.health_set_updated_at();

create or replace function private.health_commit_items(
  p_name text,
  p_source text,
  p_eaten_at timestamptz,
  p_meal_type text,
  p_package_id uuid,
  p_items jsonb,
  p_confidence numeric default 1
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_eaten_at timestamptz := coalesce(p_eaten_at, timezone('utc', now()));
  v_eaten_on date := (v_eaten_at at time zone 'Asia/Jerusalem')::date;
  v_meal_type text;
  v_package public.meal_packages%rowtype;
  v_log public.meal_logs%rowtype;
  v_item jsonb;
  v_food public.food_items%rowtype;
  v_quantity numeric;
  v_serving_amount numeric;
  v_serving_unit text;
  v_factor numeric;
  v_pattern text;
  v_day jsonb;
begin
  if v_user is null then
    raise exception 'health commit requires an authenticated user';
  end if;

  if p_source not in ('manual', 'package', 'quick_add', 'telegram_text', 'telegram_image', 'agent') then
    raise exception 'invalid source';
  end if;

  if p_items is null or pg_catalog.jsonb_typeof(p_items) <> 'array' or pg_catalog.jsonb_array_length(p_items) = 0 then
    raise exception 'health commit requires at least one item';
  end if;

  if p_package_id is not null then
    select * into v_package
    from public.meal_packages
    where id = p_package_id
      and user_id = v_user
      and archived = false;

    if v_package.id is null then
      raise exception 'package not found';
    end if;
  end if;

  v_meal_type := p_meal_type;
  if v_meal_type is null then
    v_meal_type := v_package.meal_type;
  end if;
  if v_meal_type is null then
    v_meal_type := 'other';
  end if;
  if v_meal_type not in ('breakfast', 'snack', 'lunch', 'dinner', 'other') then
    raise exception 'invalid meal_type';
  end if;

  insert into public.meal_logs (
    user_id, eaten_at, eaten_on, meal_type, name, source, package_id, confidence
  ) values (
    v_user, v_eaten_at, v_eaten_on, v_meal_type, p_name, p_source, p_package_id, p_confidence
  )
  returning * into v_log;

  for v_item in
    select value from pg_catalog.jsonb_array_elements(p_items)
  loop
    select * into v_food
    from public.food_items
    where id = (v_item->>'food_item_id')::uuid
      and user_id = v_user
      and archived = false;

    if v_food.id is null then
      raise exception 'food item not found';
    end if;

    v_quantity := coalesce((v_item->>'quantity')::numeric, 1);
    v_serving_amount := coalesce((v_item->>'serving_amount')::numeric, v_food.serving_amount);
    v_serving_unit := coalesce(v_item->>'serving_unit', v_food.serving_unit);

    if v_quantity <= 0 or v_serving_amount <= 0 then
      raise exception 'quantity must be positive';
    end if;

    -- Convert the logged amount into the food item's reference unit.
    -- Contract: to_amount = from_amount * factor.
    -- Example: 1 unit banana = 120 gram, so unit -> gram factor is 120.
    if v_serving_unit = v_food.serving_unit then
      v_factor := (v_quantity * v_serving_amount) / v_food.serving_amount;
    else
      -- Direct row: logged unit -> food unit, food_amount = logged_amount * factor
      -- Reverse row: food unit -> logged unit, food_amount = logged_amount / factor
      select case
        when c.from_unit = v_serving_unit and c.to_unit = v_food.serving_unit
          then c.factor
        else 1 / c.factor
      end
      into v_factor
      from public.food_item_conversions c
      where c.user_id = v_user
        and c.food_item_id = v_food.id
        and (
          (c.from_unit = v_serving_unit and c.to_unit = v_food.serving_unit)
          or
          (c.from_unit = v_food.serving_unit and c.to_unit = v_serving_unit)
        )
      limit 1;

      if v_factor is null then
        raise exception 'missing unit conversion';
      end if;

      v_factor := (v_quantity * v_serving_amount * v_factor) / v_food.serving_amount;
    end if;

    insert into public.meal_log_items (
      user_id, meal_log_id, food_item_id, name_snapshot,
      quantity, serving_amount, serving_unit,
      calories, protein_g, carbs_g, fat_g, fiber_g,
      estimated, confidence
    ) values (
      v_user, v_log.id, v_food.id, v_food.name,
      v_quantity, v_serving_amount, v_serving_unit,
      round(v_food.calories * v_factor, 4),
      round(v_food.protein_g * v_factor, 4),
      round(v_food.carbs_g * v_factor, 4),
      round(v_food.fat_g * v_factor, 4),
      round(v_food.fiber_g * v_factor, 4),
      false, p_confidence
    );

    update public.food_items
    set usage_count = usage_count + 1,
        last_used_at = v_eaten_at
    where id = v_food.id
      and user_id = v_user;
  end loop;

  update public.meal_logs as logs
  set total_calories = summary.calories,
      total_protein_g = summary.protein_g,
      total_carbs_g = summary.carbs_g,
      total_fat_g = summary.fat_g,
      total_fiber_g = summary.fiber_g
  from (
    select
      coalesce(sum(calories), 0) as calories,
      coalesce(sum(protein_g), 0) as protein_g,
      coalesce(sum(carbs_g), 0) as carbs_g,
      coalesce(sum(fat_g), 0) as fat_g,
      coalesce(sum(fiber_g), 0) as fiber_g
    from public.meal_log_items
    where meal_log_id = v_log.id
      and user_id = v_user
  ) as summary
  where logs.id = v_log.id
    and logs.user_id = v_user
  returning logs.* into v_log;

  select pg_catalog.string_agg(part, '|' order by part)
  into v_pattern
  from (
    select
      coalesce(food_item_id::text, pg_catalog.lower(name_snapshot))
      || ':' || serving_unit || ':' ||
      case
        when serving_unit in ('unit', 'slice', 'scoop', 'cup') then
          pg_catalog.btrim(pg_catalog.to_char(pg_catalog.round((quantity * serving_amount) * 2) / 2, 'FM999999990.0'))
        when (quantity * serving_amount) <= 40 then
          pg_catalog.btrim(pg_catalog.to_char(pg_catalog.round((quantity * serving_amount) / 10) * 10, 'FM999999990'))
        else
          pg_catalog.btrim(pg_catalog.to_char(pg_catalog.round((quantity * serving_amount) / 25) * 25, 'FM999999990'))
      end as part
    from public.meal_log_items
    where meal_log_id = v_log.id
      and user_id = v_user
  ) as parts;

  update public.meal_logs
  set pattern_key = v_pattern
  where id = v_log.id
    and user_id = v_user
  returning * into v_log;

  insert into public.meal_pattern_stats (
    user_id, pattern_key, occurrence_count, last_eaten_at, last_meal_log_id
  ) values (
    v_user, v_pattern, 1, v_eaten_at, v_log.id
  )
  on conflict (user_id, pattern_key) do update
  set occurrence_count = public.meal_pattern_stats.occurrence_count + 1,
      last_eaten_at = excluded.last_eaten_at,
      last_meal_log_id = excluded.last_meal_log_id;

  if p_package_id is not null then
    update public.meal_packages
    set usage_count = usage_count + 1,
        last_used_at = v_eaten_at
    where id = p_package_id
      and user_id = v_user;
  end if;

  select pg_catalog.jsonb_build_object(
    'calories', coalesce(sum(total_calories), 0),
    'protein_g', coalesce(sum(total_protein_g), 0),
    'carbs_g', coalesce(sum(total_carbs_g), 0),
    'fat_g', coalesce(sum(total_fat_g), 0),
    'fiber_g', coalesce(sum(total_fiber_g), 0)
  )
  into v_day
  from public.meal_logs
  where user_id = v_user
    and eaten_on = v_eaten_on;

  return pg_catalog.jsonb_build_object(
    'meal_log', pg_catalog.to_jsonb(v_log),
    'totals', pg_catalog.jsonb_build_object(
      'calories', v_log.total_calories,
      'protein_g', v_log.total_protein_g,
      'carbs_g', v_log.total_carbs_g,
      'fat_g', v_log.total_fat_g,
      'fiber_g', v_log.total_fiber_g
    ),
    'day_totals', v_day
  );
end;
$$;

create or replace function public.health_quick_add_package(
  p_package_id uuid,
  p_eaten_at timestamptz default null,
  p_meal_type text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_package public.meal_packages%rowtype;
  v_items jsonb;
begin
  if v_user is null then
    raise exception 'health quick add requires an authenticated user';
  end if;

  select * into v_package
  from public.meal_packages
  where id = p_package_id
    and user_id = v_user
    and archived = false;

  if v_package.id is null then
    raise exception 'package not found';
  end if;

  select coalesce(
    pg_catalog.jsonb_agg(
      pg_catalog.jsonb_build_object(
        'food_item_id', food_item_id,
        'quantity', quantity,
        'serving_amount', serving_amount,
        'serving_unit', serving_unit
      )
      order by sort_order
    ),
    '[]'::jsonb
  )
  into v_items
  from public.meal_package_items
  where package_id = v_package.id
    and user_id = v_user;

  if v_items = '[]'::jsonb then
    raise exception 'package has no items';
  end if;

  return private.health_commit_items(
    v_package.name,
    'quick_add',
    p_eaten_at,
    coalesce(p_meal_type, v_package.meal_type),
    v_package.id,
    v_items,
    1
  );
end;
$$;

create or replace function public.health_quick_add_food(
  p_food_item_id uuid,
  p_quantity numeric default 1,
  p_eaten_at timestamptz default null,
  p_meal_type text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_food public.food_items%rowtype;
begin
  if v_user is null then
    raise exception 'health quick add requires an authenticated user';
  end if;

  if coalesce(p_quantity, 1) <= 0 then
    raise exception 'quantity must be positive';
  end if;

  select * into v_food
  from public.food_items
  where id = p_food_item_id
    and user_id = v_user
    and archived = false;

  if v_food.id is null then
    raise exception 'food item not found';
  end if;

  return private.health_commit_items(
    v_food.name,
    'quick_add',
    p_eaten_at,
    p_meal_type,
    null,
    pg_catalog.jsonb_build_array(
      pg_catalog.jsonb_build_object(
        'food_item_id', v_food.id,
        'quantity', coalesce(p_quantity, 1),
        'serving_amount', v_food.serving_amount,
        'serving_unit', v_food.serving_unit
      )
    ),
    1
  );
end;
$$;

revoke all on schema private from public, anon, authenticated;
revoke all on function public.health_set_updated_at() from public, anon, authenticated;
revoke all on function private.health_commit_items(text, text, timestamptz, text, uuid, jsonb, numeric) from public, anon, authenticated;
revoke all on function public.health_quick_add_package(uuid, timestamptz, text) from public, anon;
revoke all on function public.health_quick_add_food(uuid, numeric, timestamptz, text) from public, anon;

grant execute on function public.health_quick_add_package(uuid, timestamptz, text) to authenticated;
grant execute on function public.health_quick_add_food(uuid, numeric, timestamptz, text) to authenticated;

alter table public.nutrition_targets enable row level security;
alter table public.food_items enable row level security;
alter table public.food_item_conversions enable row level security;
alter table public.meal_packages enable row level security;
alter table public.meal_package_items enable row level security;
alter table public.food_aliases enable row level security;
alter table public.meal_logs enable row level security;
alter table public.meal_log_items enable row level security;
alter table public.meal_drafts enable row level security;
alter table public.meal_draft_items enable row level security;
alter table public.meal_pattern_stats enable row level security;

revoke all on table
  public.nutrition_targets,
  public.food_items,
  public.food_item_conversions,
  public.meal_packages,
  public.meal_package_items,
  public.food_aliases,
  public.meal_logs,
  public.meal_log_items,
  public.meal_drafts,
  public.meal_draft_items,
  public.meal_pattern_stats
from public, anon, authenticated;

grant select, insert, update, delete on table
  public.nutrition_targets,
  public.food_items,
  public.food_item_conversions,
  public.meal_packages,
  public.meal_package_items,
  public.food_aliases,
  public.meal_drafts,
  public.meal_draft_items
to authenticated;

grant select on table
  public.meal_logs,
  public.meal_log_items,
  public.meal_pattern_stats
to authenticated;

create policy health_nutrition_targets_select on public.nutrition_targets
  for select to authenticated using ((select auth.uid()) = user_id);
create policy health_nutrition_targets_insert on public.nutrition_targets
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy health_nutrition_targets_update on public.nutrition_targets
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
create policy health_nutrition_targets_delete on public.nutrition_targets
  for delete to authenticated using ((select auth.uid()) = user_id);

create policy health_food_items_select on public.food_items
  for select to authenticated using ((select auth.uid()) = user_id);
create policy health_food_items_insert on public.food_items
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy health_food_items_update on public.food_items
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
create policy health_food_items_delete on public.food_items
  for delete to authenticated using ((select auth.uid()) = user_id);

create policy health_food_item_conversions_select on public.food_item_conversions
  for select to authenticated using ((select auth.uid()) = user_id);
create policy health_food_item_conversions_insert on public.food_item_conversions
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy health_food_item_conversions_update on public.food_item_conversions
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
create policy health_food_item_conversions_delete on public.food_item_conversions
  for delete to authenticated using ((select auth.uid()) = user_id);

create policy health_meal_packages_select on public.meal_packages
  for select to authenticated using ((select auth.uid()) = user_id);
create policy health_meal_packages_insert on public.meal_packages
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy health_meal_packages_update on public.meal_packages
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
create policy health_meal_packages_delete on public.meal_packages
  for delete to authenticated using ((select auth.uid()) = user_id);

create policy health_meal_package_items_select on public.meal_package_items
  for select to authenticated using ((select auth.uid()) = user_id);
create policy health_meal_package_items_insert on public.meal_package_items
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy health_meal_package_items_update on public.meal_package_items
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
create policy health_meal_package_items_delete on public.meal_package_items
  for delete to authenticated using ((select auth.uid()) = user_id);

create policy health_food_aliases_select on public.food_aliases
  for select to authenticated using ((select auth.uid()) = user_id);
create policy health_food_aliases_insert on public.food_aliases
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy health_food_aliases_update on public.food_aliases
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
create policy health_food_aliases_delete on public.food_aliases
  for delete to authenticated using ((select auth.uid()) = user_id);

create policy health_meal_logs_select on public.meal_logs
  for select to authenticated using ((select auth.uid()) = user_id);

create policy health_meal_log_items_select on public.meal_log_items
  for select to authenticated using ((select auth.uid()) = user_id);

create policy health_meal_drafts_select on public.meal_drafts
  for select to authenticated using ((select auth.uid()) = user_id);
create policy health_meal_drafts_insert on public.meal_drafts
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy health_meal_drafts_update on public.meal_drafts
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
create policy health_meal_drafts_delete on public.meal_drafts
  for delete to authenticated using ((select auth.uid()) = user_id);

create policy health_meal_draft_items_select on public.meal_draft_items
  for select to authenticated using ((select auth.uid()) = user_id);
create policy health_meal_draft_items_insert on public.meal_draft_items
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy health_meal_draft_items_update on public.meal_draft_items
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
create policy health_meal_draft_items_delete on public.meal_draft_items
  for delete to authenticated using ((select auth.uid()) = user_id);

create policy health_meal_pattern_stats_select on public.meal_pattern_stats
  for select to authenticated using ((select auth.uid()) = user_id);
