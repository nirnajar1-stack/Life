-- Health Phase 3: AI estimates stay on the draft until commit.
-- Do not apply this file to Production until a separate approval.
-- Base nutrients describe base_serving_amount of base_serving_unit.
-- Eaten nutrients = base nutrients * factor.
-- factor = quantity * serving_amount, converted into the base unit, divided by base_serving_amount.
-- A unit change is used only when the units match or a conversion row exists.

alter table public.food_items
  add column if not exists name_normalized text,
  add column if not exists brand_normalized text not null default '';

alter table public.meal_draft_items
  add column if not exists brand text,
  add column if not exists nutrition_source text,
  add column if not exists assumptions text[] not null default '{}',
  add column if not exists estimated_weight_g numeric,
  add column if not exists needs_review boolean not null default false,
  add column if not exists base_serving_amount numeric,
  add column if not exists base_serving_unit text,
  add column if not exists base_calories numeric,
  add column if not exists base_protein_g numeric,
  add column if not exists base_carbs_g numeric,
  add column if not exists base_fat_g numeric,
  add column if not exists base_fiber_g numeric,
  add column if not exists save_to_library boolean not null default false;

alter table public.meal_draft_items
  alter column calories drop not null,
  alter column protein_g drop not null,
  alter column carbs_g drop not null,
  alter column fat_g drop not null,
  alter column fiber_g drop not null,
  alter column calories drop default,
  alter column protein_g drop default,
  alter column carbs_g drop default,
  alter column fat_g drop default,
  alter column fiber_g drop default;

alter table public.meal_log_items
  add column if not exists nutrition_source text,
  add column if not exists assumptions text[] not null default '{}',
  add column if not exists estimated_weight_g numeric,
  add column if not exists brand_snapshot text;

create table if not exists public.health_ai_usage (
  user_id uuid primary key references auth.users(id) on delete cascade,
  day date not null,
  day_count integer not null default 0 check (day_count >= 0),
  month text not null,
  month_count integer not null default 0 check (month_count >= 0)
);

create table if not exists public.health_ai_calls (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default timezone('utc', now()),
  model text not null,
  latency_ms integer,
  prompt_tokens integer,
  output_tokens integer,
  status text not null,
  error_code text
);

alter table public.health_ai_usage enable row level security;
alter table public.health_ai_calls enable row level security;

revoke all on table public.health_ai_usage from public, anon, authenticated;
revoke all on table public.health_ai_calls from public, anon, authenticated;
grant select, insert, update on table public.health_ai_usage to service_role;
grant select, insert on table public.health_ai_calls to service_role;

create or replace function private.health_normalize_name(p_name text)
returns text
language sql
immutable
set search_path = ''
as $$
  select pg_catalog.btrim(pg_catalog.regexp_replace(pg_catalog.lower(coalesce(p_name, '')), '\s+', ' ', 'g'));
$$;

update public.food_items
set name_normalized = private.health_normalize_name(name),
    brand_normalized = private.health_normalize_name(brand)
where name_normalized is null;

alter table public.food_items
  alter column name_normalized set not null;

create unique index if not exists food_items_user_name_brand_uidx
  on public.food_items (user_id, name_normalized, brand_normalized)
  where archived = false;

create or replace function private.health_food_normalize_bi()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.name_normalized := private.health_normalize_name(new.name);
  new.brand_normalized := private.health_normalize_name(new.brand);
  return new;
end;
$$;

drop trigger if exists food_items_normalize on public.food_items;
create trigger food_items_normalize
before insert or update of name, brand on public.food_items
for each row execute procedure private.health_food_normalize_bi();

create or replace function private.health_unit_factor(
  p_user_id uuid,
  p_food_item_id uuid,
  p_from_unit text,
  p_to_unit text
) returns numeric
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_factor numeric;
begin
  if p_from_unit = p_to_unit then
    return 1;
  end if;
  if p_food_item_id is null then
    return null;
  end if;
  select case
    when c.from_unit = p_from_unit and c.to_unit = p_to_unit then c.factor
    else 1 / c.factor
  end
  into v_factor
  from public.food_item_conversions c
  where c.user_id = p_user_id
    and c.food_item_id = p_food_item_id
    and (
      (c.from_unit = p_from_unit and c.to_unit = p_to_unit)
      or
      (c.from_unit = p_to_unit and c.to_unit = p_from_unit)
    )
  limit 1;
  return v_factor;
end;
$$;

create or replace function private.health_scale_factor(
  p_quantity numeric,
  p_serving_amount numeric,
  p_serving_unit text,
  p_base_amount numeric,
  p_base_unit text,
  p_conversion numeric
) returns numeric
language sql
immutable
set search_path = ''
as $$
  select case
    when p_quantity is null or p_serving_amount is null or p_base_amount is null then null
    when p_quantity <= 0 or p_serving_amount <= 0 or p_base_amount <= 0 then null
    when p_serving_unit = p_base_unit then (p_quantity * p_serving_amount) / p_base_amount
    when p_conversion is null or p_conversion <= 0 then null
    else (p_quantity * p_serving_amount * p_conversion) / p_base_amount
  end;
$$;

create or replace function private.health_apply_preview(
  p_user_id uuid,
  p_item_id uuid
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item public.meal_draft_items%rowtype;
  v_food public.food_items%rowtype;
  v_factor numeric;
  v_conversion numeric;
begin
  select * into v_item
  from public.meal_draft_items
  where id = p_item_id and user_id = p_user_id;

  if v_item.id is null then
    return;
  end if;

  if v_item.food_item_id is not null and v_item.nutrition_source is distinct from 'manual' then
    select * into v_food
    from public.food_items
    where id = v_item.food_item_id and user_id = p_user_id and archived = false;

    v_factor := private.health_item_factor(
      p_user_id, v_item.food_item_id, v_item.quantity, v_item.serving_amount, v_item.serving_unit
    );

    if v_food.id is null or v_factor is null then
      update public.meal_draft_items
      set calories = null, protein_g = null, carbs_g = null, fat_g = null, fiber_g = null
      where id = p_item_id and user_id = p_user_id;
      return;
    end if;

    update public.meal_draft_items
    set calories = round(v_food.calories * v_factor, 4),
        protein_g = round(v_food.protein_g * v_factor, 4),
        carbs_g = round(v_food.carbs_g * v_factor, 4),
        fat_g = round(v_food.fat_g * v_factor, 4),
        fiber_g = round(v_food.fiber_g * v_factor, 4),
        estimated = (v_food.source = 'ai_estimate'),
        nutrition_source = case
          when v_food.source = 'ai_estimate' then 'ai_estimate'
          when v_item.food_item_draft->>'match_stage' in ('package_exact', 'alias')
            and v_item.food_item_draft->>'matched_package' = 'true' then 'package'
          when v_item.food_item_draft->>'match_stage' = 'history' then 'history'
          when v_item.food_item_draft->>'match_stage' in ('package_exact') then 'package'
          else coalesce(v_item.nutrition_source, 'catalog')
        end,
        base_serving_amount = v_food.serving_amount,
        base_serving_unit = v_food.serving_unit,
        base_calories = v_food.calories,
        base_protein_g = v_food.protein_g,
        base_carbs_g = v_food.carbs_g,
        base_fat_g = v_food.fat_g,
        base_fiber_g = v_food.fiber_g,
        needs_review = false
    where id = p_item_id and user_id = p_user_id;
    return;
  end if;

  if v_item.base_serving_amount is null or v_item.base_serving_unit is null then
    update public.meal_draft_items
    set calories = null, protein_g = null, carbs_g = null, fat_g = null, fiber_g = null
    where id = p_item_id and user_id = p_user_id;
    return;
  end if;

  v_conversion := private.health_unit_factor(
    p_user_id, null, v_item.serving_unit, v_item.base_serving_unit
  );
  v_factor := private.health_scale_factor(
    v_item.quantity, v_item.serving_amount, v_item.serving_unit,
    v_item.base_serving_amount, v_item.base_serving_unit, v_conversion
  );

  update public.meal_draft_items
  set calories = case when v_factor is null or base_calories is null then null else round(base_calories * v_factor, 4) end,
      protein_g = case when v_factor is null or base_protein_g is null then null else round(base_protein_g * v_factor, 4) end,
      carbs_g = case when v_factor is null or base_carbs_g is null then null else round(base_carbs_g * v_factor, 4) end,
      fat_g = case when v_factor is null or base_fat_g is null then null else round(base_fat_g * v_factor, 4) end,
      fiber_g = case when v_factor is null or base_fiber_g is null then null else round(base_fiber_g * v_factor, 4) end,
      estimated = true
  where id = p_item_id and user_id = p_user_id;
end;
$$;

create or replace function private.health_draft_block_reason(
  p_user_id uuid,
  p_draft_id uuid
) returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item public.meal_draft_items%rowtype;
  v_food public.food_items%rowtype;
  v_reason text;
  v_conversion numeric;
  v_factor numeric;
begin
  if not exists (
    select 1 from public.meal_draft_items
    where meal_draft_id = p_draft_id and user_id = p_user_id
  ) then
    return 'unresolved_item';
  end if;

  for v_item in
    select * from public.meal_draft_items
    where meal_draft_id = p_draft_id and user_id = p_user_id
    order by sort_order, id
  loop
    v_reason := v_item.food_item_draft->>'reason';
    if v_reason = 'ambiguous_match' then
      return 'ambiguous_match';
    end if;
    if v_item.needs_review then
      return 'needs_review';
    end if;

    if v_item.food_item_id is not null and v_item.nutrition_source is distinct from 'manual' then
      select * into v_food
      from public.food_items
      where id = v_item.food_item_id and user_id = p_user_id and archived = false;
      if v_food.id is null then
        return 'food_unavailable';
      end if;
      if private.health_item_factor(
        p_user_id, v_item.food_item_id, v_item.quantity, v_item.serving_amount, v_item.serving_unit
      ) is null then
        return 'missing_unit_conversion';
      end if;
    else
      v_conversion := private.health_unit_factor(p_user_id, null, v_item.serving_unit, v_item.base_serving_unit);
      v_factor := private.health_scale_factor(
        v_item.quantity, v_item.serving_amount, v_item.serving_unit,
        v_item.base_serving_amount, v_item.base_serving_unit, v_conversion
      );
      if v_item.base_calories is null or v_factor is null then
        return coalesce(v_reason, case when v_factor is null and v_item.base_serving_unit is not null then 'missing_unit_conversion' else 'unresolved_item' end);
      end if;
    end if;

    if v_item.calories is null or v_item.protein_g is null or v_item.carbs_g is null
       or v_item.fat_g is null or v_item.fiber_g is null then
      return 'needs_review';
    end if;
  end loop;

  return null;
end;
$$;

create or replace function private.health_replace_draft_items(
  p_user_id uuid,
  p_draft_id uuid,
  p_items jsonb
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item jsonb;
  v_food_id uuid;
  v_item_id uuid;
  v_quantity numeric;
  v_serving_amount numeric;
  v_serving_unit text;
  v_sort integer := 0;
  v_source text;
begin
  if p_items is null or pg_catalog.jsonb_typeof(p_items) <> 'array' then
    raise exception 'draft items must be an array';
  end if;

  delete from public.meal_draft_items
  where meal_draft_id = p_draft_id and user_id = p_user_id;

  for v_item in
    select value from pg_catalog.jsonb_array_elements(p_items)
  loop
    v_sort := v_sort + 1;
    v_food_id := nullif(v_item->>'food_item_id', '')::uuid;
    v_quantity := coalesce((v_item->>'quantity')::numeric, 1);
    v_serving_amount := coalesce((v_item->>'serving_amount')::numeric, 1);
    v_serving_unit := coalesce(v_item->>'serving_unit', 'unit');
    v_source := nullif(v_item->>'nutrition_source', '');

    if v_quantity <= 0 or v_serving_amount <= 0 then
      raise exception 'quantity must be positive';
    end if;
    if v_serving_unit not in ('unit', 'gram', 'ml', 'cup', 'slice', 'scoop') then
      raise exception 'invalid serving_unit';
    end if;
    if v_food_id is not null and not exists (
      select 1 from public.food_items where id = v_food_id and user_id = p_user_id
    ) then
      raise exception 'food item not found';
    end if;
    if v_source is not null and v_source not in ('catalog', 'package', 'history', 'ai_estimate', 'manual') then
      raise exception 'invalid nutrition_source';
    end if;

    insert into public.meal_draft_items (
      user_id, meal_draft_id, food_item_id, food_item_draft, name, brand,
      quantity, serving_amount, serving_unit, confidence, sort_order,
      nutrition_source, assumptions, estimated_weight_g, needs_review,
      base_serving_amount, base_serving_unit,
      base_calories, base_protein_g, base_carbs_g, base_fat_g, base_fiber_g,
      estimated, save_to_library
    ) values (
      p_user_id, p_draft_id, v_food_id,
      pg_catalog.jsonb_build_object(
        'match_stage', v_item->>'match_stage',
        'resolved', v_food_id is not null,
        'reason', v_item->>'reason',
        'candidates', coalesce(v_item->'candidates', '[]'::jsonb),
        'matched_package', case when v_item->>'match_stage' in ('package_exact', 'alias') then 'true' else 'false' end
      ),
      coalesce(nullif(v_item->>'name', ''), 'פריט'),
      nullif(v_item->>'brand', ''),
      v_quantity, v_serving_amount, v_serving_unit,
      nullif(v_item->>'confidence', '')::numeric,
      v_sort,
      v_source,
      coalesce(array(select pg_catalog.jsonb_array_elements_text(coalesce(v_item->'assumptions', '[]'::jsonb))), '{}'),
      nullif(v_item->>'estimated_weight_g', '')::numeric,
      coalesce((v_item->>'needs_review')::boolean, false),
      nullif(v_item->>'base_serving_amount', '')::numeric,
      nullif(v_item->>'base_serving_unit', ''),
      nullif(v_item->>'base_calories', '')::numeric,
      nullif(v_item->>'base_protein_g', '')::numeric,
      nullif(v_item->>'base_carbs_g', '')::numeric,
      nullif(v_item->>'base_fat_g', '')::numeric,
      nullif(v_item->>'base_fiber_g', '')::numeric,
      coalesce((v_item->>'estimated')::boolean, v_source = 'ai_estimate', false),
      coalesce((v_item->>'save_to_library')::boolean, false)
    )
    returning id into v_item_id;

    -- Manual edits arrive as the nutrients for the amount currently shown.
    -- Store that amount as the new base and keep the displayed quantity,
    -- so a later quantity change scales the edited numbers.
    if (v_item ? 'calories') and coalesce(v_item->>'manual_edit', 'false') = 'true' then
      update public.meal_draft_items
      set base_serving_amount = v_quantity * v_serving_amount,
          base_serving_unit = v_serving_unit,
          base_calories = nullif(v_item->>'calories', '')::numeric,
          base_protein_g = nullif(v_item->>'protein_g', '')::numeric,
          base_carbs_g = nullif(v_item->>'carbs_g', '')::numeric,
          base_fat_g = nullif(v_item->>'fat_g', '')::numeric,
          base_fiber_g = nullif(v_item->>'fiber_g', '')::numeric,
          nutrition_source = 'manual',
          estimated = true,
          needs_review = (
            nullif(v_item->>'calories', '') is null
            or nullif(v_item->>'protein_g', '') is null
            or nullif(v_item->>'carbs_g', '') is null
            or nullif(v_item->>'fat_g', '') is null
            or nullif(v_item->>'fiber_g', '') is null
          )
      where id = v_item_id and user_id = p_user_id;
    end if;

    perform private.health_apply_preview(p_user_id, v_item_id);
  end loop;
end;
$$;

create or replace function private.health_draft_payload(
  p_user_id uuid,
  p_draft_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_draft public.meal_drafts%rowtype;
  v_reason text;
begin
  perform private.health_require_user(p_user_id);
  select * into v_draft from public.meal_drafts where id = p_draft_id and user_id = p_user_id;
  if v_draft.id is null then
    return null;
  end if;
  v_reason := private.health_draft_block_reason(p_user_id, p_draft_id);

  return pg_catalog.jsonb_build_object(
    'id', v_draft.id,
    'status', v_draft.status,
    'name', v_draft.name,
    'meal_type', v_draft.meal_type,
    'meal_type_source', v_draft.meal_type_source,
    'eaten_at', v_draft.eaten_at,
    'raw_text', v_draft.raw_text,
    'source', v_draft.source,
    'matched_package_id', v_draft.matched_package_id,
    'confidence', v_draft.confidence,
    'requires_confirmation', true,
    'can_commit', v_reason is null and v_draft.status = 'open',
    'block_reason', v_reason,
    'committed_meal_log_id', v_draft.committed_meal_log_id,
    'items', coalesce((
      select pg_catalog.jsonb_agg(
        pg_catalog.jsonb_build_object(
          'id', items.id,
          'name', items.name,
          'brand', items.brand,
          'food_item_id', items.food_item_id,
          'quantity', items.quantity,
          'serving_amount', items.serving_amount,
          'serving_unit', items.serving_unit,
          'calories', items.calories,
          'protein_g', items.protein_g,
          'carbs_g', items.carbs_g,
          'fat_g', items.fat_g,
          'fiber_g', items.fiber_g,
          'match_stage', items.food_item_draft->>'match_stage',
          'confidence', items.confidence,
          'resolved', items.food_item_id is not null or (
            items.calories is not null and items.needs_review = false
          ),
          'reason', items.food_item_draft->>'reason',
          'candidates', coalesce(items.food_item_draft->'candidates', '[]'::jsonb),
          'nutrition_source', items.nutrition_source,
          'estimated', items.estimated,
          'assumptions', to_jsonb(items.assumptions),
          'estimated_weight_g', items.estimated_weight_g,
          'needs_review', items.needs_review,
          'base_serving_amount', items.base_serving_amount,
          'base_serving_unit', items.base_serving_unit,
          'base_calories', items.base_calories,
          'base_protein_g', items.base_protein_g,
          'base_carbs_g', items.base_carbs_g,
          'base_fat_g', items.base_fat_g,
          'base_fiber_g', items.base_fiber_g,
          'save_to_library', items.save_to_library
        )
        order by items.sort_order, items.id
      )
      from public.meal_draft_items items
      where items.meal_draft_id = v_draft.id and items.user_id = p_user_id
    ), '[]'::jsonb)
  );
end;
$$;

create or replace function private.health_pattern_part(
  p_food_item_id uuid,
  p_food_source text,
  p_name text,
  p_quantity numeric,
  p_serving_amount numeric,
  p_serving_unit text
) returns text
language sql
immutable
set search_path = ''
as $$
  select
    case
      when p_food_source = 'ai_estimate' or p_food_item_id is null
        then private.health_normalize_name(p_name)
      else p_food_item_id::text
    end
    || ':' || p_serving_unit || ':' ||
    case
      when p_serving_unit in ('unit', 'slice', 'scoop', 'cup') then
        pg_catalog.btrim(pg_catalog.to_char(pg_catalog.round((p_quantity * p_serving_amount) * 2) / 2, 'FM999999990.0'))
      when (p_quantity * p_serving_amount) <= 40 then
        pg_catalog.btrim(pg_catalog.to_char(pg_catalog.round((p_quantity * p_serving_amount) / 10) * 10, 'FM999999990'))
      else
        pg_catalog.btrim(pg_catalog.to_char(pg_catalog.round((p_quantity * p_serving_amount) / 25) * 25, 'FM999999990'))
    end;
$$;

create or replace function private.health_commit_items(
  p_name text,
  p_source text,
  p_eaten_at timestamptz,
  p_meal_type text,
  p_package_id uuid,
  p_items jsonb,
  p_confidence numeric default 1,
  p_user_id uuid default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := coalesce(p_user_id, auth.uid());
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
  v_food_id uuid;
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
    where id = p_package_id and user_id = v_user and archived = false;
    if v_package.id is null then
      raise exception 'package not found';
    end if;
  end if;

  v_meal_type := coalesce(p_meal_type, v_package.meal_type, 'other');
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
    v_food_id := nullif(v_item->>'food_item_id', '')::uuid;
    v_quantity := coalesce((v_item->>'quantity')::numeric, 1);
    v_serving_amount := coalesce((v_item->>'serving_amount')::numeric, 1);
    v_serving_unit := coalesce(v_item->>'serving_unit', 'unit');
    if v_quantity <= 0 or v_serving_amount <= 0 then
      raise exception 'quantity must be positive';
    end if;

    v_food := null;
    if v_food_id is not null then
      select * into v_food
      from public.food_items
      where id = v_food_id and user_id = v_user and archived = false;
      if v_food.id is null then
        raise exception 'food item not found';
      end if;
    end if;

    if v_item ? 'calories' and (v_item->>'snapshot') = 'true' then
      if v_item->>'calories' is null or v_item->>'protein_g' is null or v_item->>'carbs_g' is null
         or v_item->>'fat_g' is null or v_item->>'fiber_g' is null then
        raise exception 'incomplete nutrition snapshot';
      end if;
      insert into public.meal_log_items (
        user_id, meal_log_id, food_item_id, name_snapshot, brand_snapshot,
        quantity, serving_amount, serving_unit,
        calories, protein_g, carbs_g, fat_g, fiber_g,
        estimated, confidence, nutrition_source, assumptions, estimated_weight_g
      ) values (
        v_user, v_log.id, v_food.id, coalesce(nullif(v_item->>'name', ''), v_food.name, 'פריט'),
        nullif(v_item->>'brand', ''),
        v_quantity, v_serving_amount, v_serving_unit,
        (v_item->>'calories')::numeric, (v_item->>'protein_g')::numeric, (v_item->>'carbs_g')::numeric,
        (v_item->>'fat_g')::numeric, (v_item->>'fiber_g')::numeric,
        coalesce((v_item->>'estimated')::boolean, false),
        coalesce((v_item->>'confidence')::numeric, p_confidence),
        nullif(v_item->>'nutrition_source', ''),
        coalesce(array(select pg_catalog.jsonb_array_elements_text(coalesce(v_item->'assumptions', '[]'::jsonb))), '{}'),
        nullif(v_item->>'estimated_weight_g', '')::numeric
      );
    else
      if v_food.id is null then
        raise exception 'food item not found';
      end if;
      v_serving_amount := coalesce((v_item->>'serving_amount')::numeric, v_food.serving_amount);
      v_serving_unit := coalesce(v_item->>'serving_unit', v_food.serving_unit);
      v_factor := private.health_item_factor(v_user, v_food.id, v_quantity, v_serving_amount, v_serving_unit);
      if v_factor is null then
        raise exception 'missing unit conversion';
      end if;
      insert into public.meal_log_items (
        user_id, meal_log_id, food_item_id, name_snapshot,
        quantity, serving_amount, serving_unit,
        calories, protein_g, carbs_g, fat_g, fiber_g,
        estimated, confidence, nutrition_source
      ) values (
        v_user, v_log.id, v_food.id, v_food.name,
        v_quantity, v_serving_amount, v_serving_unit,
        round(v_food.calories * v_factor, 4),
        round(v_food.protein_g * v_factor, 4),
        round(v_food.carbs_g * v_factor, 4),
        round(v_food.fat_g * v_factor, 4),
        round(v_food.fiber_g * v_factor, 4),
        v_food.source = 'ai_estimate', p_confidence,
        case when v_food.source = 'ai_estimate' then 'ai_estimate' else 'catalog' end
      );
    end if;

    if v_food.id is not null then
      update public.food_items
      set usage_count = usage_count + 1, last_used_at = v_eaten_at
      where id = v_food.id and user_id = v_user;
    end if;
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
    where meal_log_id = v_log.id and user_id = v_user
  ) as summary
  where logs.id = v_log.id and logs.user_id = v_user
  returning logs.* into v_log;

  select pg_catalog.string_agg(part, '|' order by part)
  into v_pattern
  from (
    select private.health_pattern_part(
      li.food_item_id, f.source, li.name_snapshot, li.quantity, li.serving_amount, li.serving_unit
    ) as part
    from public.meal_log_items li
    left join public.food_items f on f.id = li.food_item_id and f.user_id = v_user
    where li.meal_log_id = v_log.id and li.user_id = v_user
  ) as parts;

  update public.meal_logs
  set pattern_key = v_pattern
  where id = v_log.id and user_id = v_user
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
    set usage_count = usage_count + 1, last_used_at = v_eaten_at
    where id = p_package_id and user_id = v_user;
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
  where user_id = v_user and eaten_on = v_eaten_on;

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

create or replace function private.health_find_food(
  p_user_id uuid,
  p_name text,
  p_brand text
) returns public.food_items
language sql
security definer
set search_path = ''
as $$
  select *
  from public.food_items
  where user_id = p_user_id
    and archived = false
    and name_normalized = private.health_normalize_name(p_name)
    and brand_normalized = private.health_normalize_name(p_brand)
  limit 1;
$$;

create or replace function private.health_ensure_food(
  p_user_id uuid,
  p_name text,
  p_brand text,
  p_serving_amount numeric,
  p_serving_unit text,
  p_calories numeric,
  p_protein numeric,
  p_carbs numeric,
  p_fat numeric,
  p_fiber numeric
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_food public.food_items%rowtype;
begin
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext(p_user_id::text || ':' || private.health_normalize_name(p_name) || ':' || private.health_normalize_name(p_brand))
  );
  v_food := private.health_find_food(p_user_id, p_name, p_brand);
  if v_food.id is not null then
    return v_food.id;
  end if;
  begin
    insert into public.food_items (
      user_id, name, brand, serving_amount, serving_unit,
      calories, protein_g, carbs_g, fat_g, fiber_g,
      source, is_verified
    ) values (
      p_user_id, pg_catalog.btrim(p_name), nullif(pg_catalog.btrim(coalesce(p_brand, '')), ''),
      p_serving_amount, p_serving_unit,
      p_calories, p_protein, p_carbs, p_fat, p_fiber,
      'ai_estimate', false
    )
    returning * into v_food;
  exception
    when unique_violation then
      v_food := private.health_find_food(p_user_id, p_name, p_brand);
      if v_food.id is null then
        raise;
      end if;
  end;
  return v_food.id;
end;
$$;

drop function if exists public.health_commit_draft(uuid, uuid);
drop function if exists private.health_commit_draft(uuid, uuid);

create or replace function private.health_commit_draft(
  p_user_id uuid,
  p_draft_id uuid,
  p_save_item_ids uuid[] default '{}',
  p_accept_links jsonb default '[]'::jsonb
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_draft public.meal_drafts%rowtype;
  v_reason text;
  v_item public.meal_draft_items%rowtype;
  v_food public.food_items%rowtype;
  v_factor numeric;
  v_changed boolean := false;
  v_items jsonb := '[]'::jsonb;
  v_commit jsonb;
  v_meal jsonb;
  v_pattern text;
  v_stats public.meal_pattern_stats%rowtype;
  v_suggestion jsonb := null;
  v_day jsonb;
  v_conflicts jsonb := '[]'::jsonb;
  v_save boolean;
  v_link uuid;
  v_food_id uuid;
begin
  perform private.health_require_user(p_user_id);

  select * into v_draft
  from public.meal_drafts
  where id = p_draft_id and user_id = p_user_id
  for update;

  if v_draft.id is null then
    return pg_catalog.jsonb_build_object('ok', false, 'error', 'draft_not_found');
  end if;
  if v_draft.status = 'discarded' then
    return pg_catalog.jsonb_build_object('ok', false, 'error', 'draft_not_open');
  end if;

  if v_draft.status = 'confirmed' then
    if v_draft.committed_meal_log_id is null then
      return pg_catalog.jsonb_build_object('ok', false, 'error', 'commit_state_invalid');
    end if;
    select pg_catalog.to_jsonb(logs) into v_meal
    from public.meal_logs logs
    where logs.id = v_draft.committed_meal_log_id and logs.user_id = p_user_id;
    if v_meal is null then
      return pg_catalog.jsonb_build_object('ok', false, 'error', 'commit_state_invalid');
    end if;
    v_suggestion := v_draft.commit_package_suggestion;
    if v_suggestion is not null then
      select * into v_stats
      from public.meal_pattern_stats
      where user_id = p_user_id and pattern_key = v_suggestion->>'pattern_key';
      if v_stats.saved_package_id is not null then
        v_suggestion := null;
      end if;
    end if;
    select pg_catalog.jsonb_build_object(
      'calories', coalesce(sum(total_calories), 0),
      'protein_g', coalesce(sum(total_protein_g), 0),
      'carbs_g', coalesce(sum(total_carbs_g), 0),
      'fat_g', coalesce(sum(total_fat_g), 0),
      'fiber_g', coalesce(sum(total_fiber_g), 0)
    ) into v_day
    from public.meal_logs
    where user_id = p_user_id and eaten_on = (v_meal->>'eaten_on')::date;
    return pg_catalog.jsonb_build_object(
      'ok', true,
      'idempotent_replay', true,
      'meal_log', v_meal,
      'totals', pg_catalog.jsonb_build_object(
        'calories', (v_meal->>'total_calories')::numeric,
        'protein_g', (v_meal->>'total_protein_g')::numeric,
        'carbs_g', (v_meal->>'total_carbs_g')::numeric,
        'fat_g', (v_meal->>'total_fat_g')::numeric,
        'fiber_g', (v_meal->>'total_fiber_g')::numeric
      ),
      'day_totals', v_day,
      'draft_id', v_draft.id,
      'draft_status', 'confirmed',
      'package_suggestion', v_suggestion
    );
  end if;

  if v_draft.status <> 'open' then
    return pg_catalog.jsonb_build_object('ok', false, 'error', 'draft_not_open');
  end if;

  perform 1 from public.meal_draft_items
  where meal_draft_id = p_draft_id and user_id = p_user_id
  for update;

  for v_item in
    select * from public.meal_draft_items
    where meal_draft_id = p_draft_id and user_id = p_user_id
  loop
    if v_item.food_item_id is not null and v_item.nutrition_source is distinct from 'manual' then
      select * into v_food from public.food_items
      where id = v_item.food_item_id and user_id = p_user_id and archived = false;
      v_factor := private.health_item_factor(
        p_user_id, v_item.food_item_id, v_item.quantity, v_item.serving_amount, v_item.serving_unit
      );
      if v_food.id is null or v_factor is null
         or v_item.calories is null
         or round(v_food.calories * v_factor, 4) <> round(v_item.calories, 4)
         or round(v_food.protein_g * v_factor, 4) <> round(v_item.protein_g, 4)
         or round(v_food.carbs_g * v_factor, 4) <> round(v_item.carbs_g, 4)
         or round(v_food.fat_g * v_factor, 4) <> round(v_item.fat_g, 4)
         or round(v_food.fiber_g * v_factor, 4) <> round(v_item.fiber_g, 4) then
        return pg_catalog.jsonb_build_object(
          'ok', false, 'error', 'draft_changed',
          'draft', private.health_draft_payload(p_user_id, p_draft_id)
        );
      end if;
    end if;
  end loop;

  v_reason := private.health_draft_block_reason(p_user_id, p_draft_id);
  if v_reason is not null then
    return pg_catalog.jsonb_build_object(
      'ok', false, 'error', 'cannot_commit', 'block_reason', v_reason,
      'draft', private.health_draft_payload(p_user_id, p_draft_id)
    );
  end if;

  for v_item in
    select * from public.meal_draft_items
    where meal_draft_id = p_draft_id and user_id = p_user_id
    order by sort_order, id
  loop
    v_save := v_item.id = any (coalesce(p_save_item_ids, '{}'));
    v_link := null;
    select nullif(link->>'food_item_id', '')::uuid into v_link
    from pg_catalog.jsonb_array_elements(coalesce(p_accept_links, '[]'::jsonb)) link
    where link->>'draft_item_id' = v_item.id::text
    limit 1;

    if v_item.food_item_id is null then
      v_food := private.health_find_food(p_user_id, v_item.name, v_item.brand);
      if v_food.id is not null and v_link is distinct from v_food.id then
        if v_food.calories is distinct from v_item.base_calories
           or v_food.protein_g is distinct from v_item.base_protein_g
           or v_food.carbs_g is distinct from v_item.base_carbs_g
           or v_food.fat_g is distinct from v_item.base_fat_g
           or v_food.fiber_g is distinct from v_item.base_fiber_g
           or v_food.serving_amount is distinct from v_item.base_serving_amount
           or v_food.serving_unit is distinct from v_item.base_serving_unit then
          v_conflicts := v_conflicts || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
            'draft_item_id', v_item.id,
            'food_item_id', v_food.id,
            'name', v_food.name,
            'calories', v_food.calories,
            'protein_g', v_food.protein_g,
            'serving_amount', v_food.serving_amount,
            'serving_unit', v_food.serving_unit
          ));
          continue;
        end if;
        v_link := v_food.id;
      end if;
      if v_link is not null then
        update public.meal_draft_items set food_item_id = v_link where id = v_item.id and user_id = p_user_id;
        v_item.food_item_id := v_link;
      elsif v_save then
        v_food_id := private.health_ensure_food(
          p_user_id, v_item.name, v_item.brand,
          v_item.base_serving_amount, v_item.base_serving_unit,
          v_item.base_calories, v_item.base_protein_g, v_item.base_carbs_g, v_item.base_fat_g, v_item.base_fiber_g
        );
        update public.meal_draft_items set food_item_id = v_food_id where id = v_item.id and user_id = p_user_id;
        v_item.food_item_id := v_food_id;
      end if;
    end if;

    if v_item.food_item_id is not null and v_item.nutrition_source is distinct from 'ai_estimate'
       and v_item.nutrition_source is distinct from 'manual' then
      select * into v_food from public.food_items
      where id = v_item.food_item_id and user_id = p_user_id and archived = false;
      v_factor := private.health_item_factor(
        p_user_id, v_item.food_item_id, v_item.quantity, v_item.serving_amount, v_item.serving_unit
      );
      if v_food.id is null or v_factor is null
         or round(v_food.calories * v_factor, 4) <> round(v_item.calories, 4)
         or round(v_food.protein_g * v_factor, 4) <> round(v_item.protein_g, 4)
         or round(v_food.carbs_g * v_factor, 4) <> round(v_item.carbs_g, 4)
         or round(v_food.fat_g * v_factor, 4) <> round(v_item.fat_g, 4)
         or round(v_food.fiber_g * v_factor, 4) <> round(v_item.fiber_g, 4) then
        v_changed := true;
      end if;
    end if;

    v_items := v_items || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
      'snapshot', 'true',
      'food_item_id', v_item.food_item_id,
      'name', v_item.name,
      'brand', v_item.brand,
      'quantity', v_item.quantity,
      'serving_amount', v_item.serving_amount,
      'serving_unit', v_item.serving_unit,
      'calories', v_item.calories,
      'protein_g', v_item.protein_g,
      'carbs_g', v_item.carbs_g,
      'fat_g', v_item.fat_g,
      'fiber_g', v_item.fiber_g,
      'estimated', v_item.estimated,
      'confidence', v_item.confidence,
      'nutrition_source', v_item.nutrition_source,
      'assumptions', to_jsonb(v_item.assumptions),
      'estimated_weight_g', v_item.estimated_weight_g
    ));
  end loop;

  if pg_catalog.jsonb_array_length(v_conflicts) > 0 then
    return pg_catalog.jsonb_build_object(
      'ok', false, 'error', 'food_match_conflict', 'conflicts', v_conflicts,
      'draft', private.health_draft_payload(p_user_id, p_draft_id)
    );
  end if;

  if v_changed then
    return pg_catalog.jsonb_build_object(
      'ok', false, 'error', 'draft_changed',
      'draft', private.health_draft_payload(p_user_id, p_draft_id)
    );
  end if;

  v_commit := private.health_commit_items(
    v_draft.name,
    case when v_draft.matched_package_id is null then 'manual' else 'package' end,
    v_draft.eaten_at, v_draft.meal_type, v_draft.matched_package_id, v_items,
    coalesce(v_draft.confidence, 1), p_user_id
  );
  v_meal := v_commit->'meal_log';
  v_pattern := v_meal->>'pattern_key';

  select * into v_stats from public.meal_pattern_stats
  where user_id = p_user_id and pattern_key = v_pattern
  for update;

  if v_draft.matched_package_id is not null then
    update public.meal_pattern_stats
    set saved_package_id = coalesce(saved_package_id, v_draft.matched_package_id)
    where user_id = p_user_id and pattern_key = v_pattern;
  elsif v_stats.saved_package_id is null
     and (
       (v_stats.occurrence_count = 1 and v_stats.last_suggested_count < 1)
       or (v_stats.occurrence_count = 4 and v_stats.last_suggested_count < 4)
     ) then
    v_suggestion := pg_catalog.jsonb_build_object(
      'pattern_key', v_pattern,
      'occurrence_count', v_stats.occurrence_count,
      'prompt', 'save_as_package'
    );
    update public.meal_pattern_stats
    set last_suggested_count = v_stats.occurrence_count, suggested_at = timezone('utc', now())
    where user_id = p_user_id and pattern_key = v_pattern;
  end if;

  update public.meal_drafts
  set status = 'confirmed',
      committed_meal_log_id = (v_meal->>'id')::uuid,
      commit_package_suggestion = v_suggestion,
      requires_confirmation = true
  where id = p_draft_id and user_id = p_user_id and status = 'open';

  if not found then
    raise exception 'commit_state_invalid';
  end if;

  return pg_catalog.jsonb_build_object(
    'ok', true,
    'idempotent_replay', false,
    'meal_log', v_meal,
    'totals', v_commit->'totals',
    'day_totals', v_commit->'day_totals',
    'draft_id', p_draft_id,
    'draft_status', 'confirmed',
    'package_suggestion', v_suggestion
  );
end;
$$;

create or replace function public.health_commit_draft(
  p_user_id uuid,
  p_draft_id uuid,
  p_save_item_ids uuid[] default '{}',
  p_accept_links jsonb default '[]'::jsonb
) returns jsonb
language sql
security definer
set search_path = ''
as $$
  select private.health_commit_draft(p_user_id, p_draft_id, p_save_item_ids, p_accept_links);
$$;

create or replace function public.health_reserve_ai_call(
  p_user_id uuid,
  p_daily_limit integer,
  p_monthly_limit integer
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_day date := (timezone('utc', now()))::date;
  v_month text := to_char(timezone('utc', now()), 'YYYY-MM');
  v_row public.health_ai_usage%rowtype;
begin
  if p_user_id is null then
    raise exception 'health user is required';
  end if;
  insert into public.health_ai_usage (user_id, day, day_count, month, month_count)
  values (p_user_id, v_day, 0, v_month, 0)
  on conflict (user_id) do nothing;

  select * into v_row from public.health_ai_usage where user_id = p_user_id for update;
  if v_row.day <> v_day then
    v_row.day := v_day;
    v_row.day_count := 0;
  end if;
  if v_row.month <> v_month then
    v_row.month := v_month;
    v_row.month_count := 0;
  end if;
  if v_row.day_count >= p_daily_limit or v_row.month_count >= p_monthly_limit then
    update public.health_ai_usage
    set day = v_row.day, day_count = v_row.day_count, month = v_row.month, month_count = v_row.month_count
    where user_id = p_user_id;
    return pg_catalog.jsonb_build_object('allowed', false, 'error', 'gemini_rate_limited');
  end if;
  update public.health_ai_usage
  set day = v_row.day, day_count = v_row.day_count + 1,
      month = v_row.month, month_count = v_row.month_count + 1
  where user_id = p_user_id;
  return pg_catalog.jsonb_build_object('allowed', true);
end;
$$;

create or replace function public.health_log_ai_call(
  p_user_id uuid,
  p_model text,
  p_latency_ms integer,
  p_prompt_tokens integer,
  p_output_tokens integer,
  p_status text,
  p_error_code text
) returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.health_ai_calls (
    user_id, model, latency_ms, prompt_tokens, output_tokens, status, error_code
  ) values (
    p_user_id, p_model, p_latency_ms, p_prompt_tokens, p_output_tokens, p_status, p_error_code
  );
$$;

drop function if exists public.health_save_package(text, jsonb, uuid, text, text, boolean);

create or replace function public.health_save_package(
  p_name text,
  p_items jsonb,
  p_package_id uuid default null,
  p_meal_type text default null,
  p_description text default null,
  p_is_favorite boolean default false,
  p_create_foods boolean default false
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_package public.meal_packages%rowtype;
  v_item jsonb;
  v_food public.food_items%rowtype;
  v_quantity numeric;
  v_serving_amount numeric;
  v_serving_unit text;
  v_factor numeric;
  v_sort integer := 0;
  v_calories numeric := 0;
  v_protein numeric := 0;
  v_carbs numeric := 0;
  v_fat numeric := 0;
  v_fiber numeric := 0;
  v_food_id uuid;
begin
  if v_user is null then
    raise exception 'health save package requires an authenticated user';
  end if;
  if p_name is null or pg_catalog.btrim(p_name) = '' then
    raise exception 'package name is required';
  end if;
  if p_meal_type is not null and p_meal_type not in ('breakfast', 'snack', 'lunch', 'dinner', 'other') then
    raise exception 'invalid meal_type';
  end if;
  if p_items is null or pg_catalog.jsonb_typeof(p_items) <> 'array' or pg_catalog.jsonb_array_length(p_items) = 0 then
    raise exception 'package requires at least one item';
  end if;

  if p_package_id is null then
    insert into public.meal_packages (user_id, name, meal_type, description, is_favorite)
    values (v_user, pg_catalog.btrim(p_name), p_meal_type, p_description, coalesce(p_is_favorite, false))
    returning * into v_package;
  else
    update public.meal_packages
    set name = pg_catalog.btrim(p_name), meal_type = p_meal_type, description = p_description,
        is_favorite = coalesce(p_is_favorite, false)
    where id = p_package_id and user_id = v_user and archived = false
    returning * into v_package;
    if v_package.id is null then
      raise exception 'package not found';
    end if;
    delete from public.meal_package_items where package_id = v_package.id and user_id = v_user;
  end if;

  for v_item in select value from pg_catalog.jsonb_array_elements(p_items)
  loop
    v_sort := v_sort + 1;
    v_food_id := nullif(v_item->>'food_item_id', '')::uuid;
    if v_food_id is null then
      if not coalesce(p_create_foods, false) then
        raise exception 'package item requires a saved food';
      end if;
      v_food_id := private.health_ensure_food(
        v_user,
        v_item->>'name',
        v_item->>'brand',
        coalesce((v_item->>'base_serving_amount')::numeric, (v_item->>'serving_amount')::numeric, 1),
        coalesce(v_item->>'base_serving_unit', v_item->>'serving_unit', 'unit'),
        (v_item->>'base_calories')::numeric,
        (v_item->>'base_protein_g')::numeric,
        (v_item->>'base_carbs_g')::numeric,
        (v_item->>'base_fat_g')::numeric,
        (v_item->>'base_fiber_g')::numeric
      );
    end if;

    select * into v_food from public.food_items
    where id = v_food_id and user_id = v_user and archived = false;
    if v_food.id is null then
      raise exception 'food item not found';
    end if;

    v_quantity := coalesce((v_item->>'quantity')::numeric, 1);
    v_serving_amount := coalesce((v_item->>'serving_amount')::numeric, v_food.serving_amount);
    v_serving_unit := coalesce(v_item->>'serving_unit', v_food.serving_unit);
    if v_quantity <= 0 or v_serving_amount <= 0 then
      raise exception 'quantity must be positive';
    end if;
    v_factor := private.health_item_factor(v_user, v_food.id, v_quantity, v_serving_amount, v_serving_unit);
    if v_factor is null then
      raise exception 'missing unit conversion';
    end if;

    insert into public.meal_package_items (
      user_id, package_id, food_item_id, quantity, serving_amount, serving_unit, sort_order
    ) values (
      v_user, v_package.id, v_food.id, v_quantity, v_serving_amount, v_serving_unit, v_sort
    );
    v_calories := v_calories + (v_food.calories * v_factor);
    v_protein := v_protein + (v_food.protein_g * v_factor);
    v_carbs := v_carbs + (v_food.carbs_g * v_factor);
    v_fat := v_fat + (v_food.fat_g * v_factor);
    v_fiber := v_fiber + (v_food.fiber_g * v_factor);
  end loop;

  update public.meal_packages
  set total_calories = pg_catalog.round(v_calories, 4),
      total_protein_g = pg_catalog.round(v_protein, 4),
      total_carbs_g = pg_catalog.round(v_carbs, 4),
      total_fat_g = pg_catalog.round(v_fat, 4),
      total_fiber_g = pg_catalog.round(v_fiber, 4)
  where id = v_package.id and user_id = v_user
  returning * into v_package;

  return pg_catalog.jsonb_build_object(
    'package', pg_catalog.to_jsonb(v_package),
    'items', (
      select coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(items) order by items.sort_order), '[]'::jsonb)
      from public.meal_package_items items
      where items.package_id = v_package.id and items.user_id = v_user
    )
  );
end;
$$;

revoke all on function private.health_commit_items(text, text, timestamptz, text, uuid, jsonb, numeric, uuid) from public, anon, authenticated;
revoke all on function private.health_commit_draft(uuid, uuid, uuid[], jsonb) from public, anon, authenticated, service_role;
revoke all on function public.health_commit_draft(uuid, uuid, uuid[], jsonb) from public, anon, authenticated;
grant execute on function public.health_commit_draft(uuid, uuid, uuid[], jsonb) to service_role;
revoke all on function public.health_reserve_ai_call(uuid, integer, integer) from public, anon, authenticated;
grant execute on function public.health_reserve_ai_call(uuid, integer, integer) to service_role;
revoke all on function public.health_log_ai_call(uuid, text, integer, integer, integer, text, text) from public, anon, authenticated;
grant execute on function public.health_log_ai_call(uuid, text, integer, integer, integer, text, text) to service_role;
revoke all on function public.health_save_package(text, jsonb, uuid, text, text, boolean, boolean) from public, anon;
grant execute on function public.health_save_package(text, jsonb, uuid, text, text, boolean, boolean) to authenticated;

revoke all on function private.health_apply_preview(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function private.health_draft_block_reason(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function private.health_replace_draft_items(uuid, uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function private.health_draft_payload(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function private.health_ensure_food(uuid, text, text, numeric, text, numeric, numeric, numeric, numeric, numeric) from public, anon, authenticated, service_role;
revoke all on function private.health_find_food(uuid, text, text) from public, anon, authenticated, service_role;
revoke all on function private.health_pattern_part(uuid, text, text, numeric, numeric, text) from public, anon, authenticated, service_role;
revoke all on function private.health_normalize_name(text) from public, anon, authenticated;
revoke all on function public.health_reserve_ai_call(uuid, integer, integer) from public;
revoke all on function public.health_log_ai_call(uuid, text, integer, integer, integer, text, text) from public;
revoke all on function public.health_commit_draft(uuid, uuid, uuid[], jsonb) from public;

notify pgrst, 'reload schema';
