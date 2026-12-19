-- Health Phase 2: MealDraft writes, idempotent commit, pattern suggestion state.
-- Do not apply this file to Production until a separate approval.
-- private functions are SECURITY DEFINER, search_path empty, and filter every query by p_user_id.

create schema if not exists private;

alter table public.meal_drafts
  add column if not exists meal_type_source text,
  add column if not exists committed_meal_log_id uuid,
  add column if not exists commit_package_suggestion jsonb;

alter table public.meal_drafts
  drop constraint if exists meal_drafts_meal_type_source_check;
alter table public.meal_drafts
  add constraint meal_drafts_meal_type_source_check
  check (
    meal_type_source is null
    or meal_type_source in ('package', 'user', 'time_suggestion')
  );

alter table public.meal_drafts
  drop constraint if exists meal_drafts_commit_state_check;
alter table public.meal_drafts
  add constraint meal_drafts_commit_state_check
  check (
    (status = 'confirmed' and committed_meal_log_id is not null)
    or
    (status <> 'confirmed' and committed_meal_log_id is null)
  );

alter table public.meal_drafts
  drop constraint if exists meal_drafts_committed_meal_fk;
alter table public.meal_drafts
  add constraint meal_drafts_committed_meal_fk
  foreign key (user_id, committed_meal_log_id)
  references public.meal_logs (user_id, id)
  on delete restrict;

create unique index if not exists meal_drafts_committed_meal_uidx
  on public.meal_drafts (user_id, committed_meal_log_id)
  where committed_meal_log_id is not null;

alter table public.meal_pattern_stats
  add column if not exists last_suggested_count integer not null default 0,
  add column if not exists saved_package_id uuid;

alter table public.meal_pattern_stats
  drop constraint if exists meal_pattern_stats_last_suggested_count_check;
alter table public.meal_pattern_stats
  add constraint meal_pattern_stats_last_suggested_count_check
  check (last_suggested_count >= 0);

alter table public.meal_pattern_stats
  drop constraint if exists meal_pattern_stats_saved_package_fk;
alter table public.meal_pattern_stats
  add constraint meal_pattern_stats_saved_package_fk
  foreign key (user_id, saved_package_id)
  references public.meal_packages (user_id, id)
  on delete set null (saved_package_id);

create index if not exists meal_pattern_stats_owner_package_idx
  on public.meal_pattern_stats (user_id, saved_package_id);

revoke insert, update, delete on table
  public.meal_drafts,
  public.meal_draft_items
from authenticated;

drop policy if exists health_meal_drafts_insert on public.meal_drafts;
drop policy if exists health_meal_drafts_update on public.meal_drafts;
drop policy if exists health_meal_drafts_delete on public.meal_drafts;
drop policy if exists health_meal_draft_items_insert on public.meal_draft_items;
drop policy if exists health_meal_draft_items_update on public.meal_draft_items;
drop policy if exists health_meal_draft_items_delete on public.meal_draft_items;

-- Phase 1 commit core stays the writer of meal snapshots.
-- p_user_id is optional so existing Quick Add wrappers keep using auth.uid().
drop function if exists private.health_commit_items(text, text, timestamptz, text, uuid, jsonb, numeric);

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

    if v_serving_unit = v_food.serving_unit then
      v_factor := (v_quantity * v_serving_amount) / v_food.serving_amount;
    else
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

create or replace function private.health_require_user(p_user_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_user_id is null then
    raise exception 'health private function requires p_user_id';
  end if;
  return p_user_id;
end;
$$;

create or replace function private.health_item_factor(
  p_user_id uuid,
  p_food_item_id uuid,
  p_quantity numeric,
  p_serving_amount numeric,
  p_serving_unit text
) returns numeric
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_food public.food_items%rowtype;
  v_factor numeric;
begin
  select * into v_food
  from public.food_items
  where id = p_food_item_id
    and user_id = p_user_id
    and archived = false;

  if v_food.id is null then
    return null;
  end if;

  if p_serving_unit = v_food.serving_unit then
    return (p_quantity * p_serving_amount) / v_food.serving_amount;
  end if;

  select case
    when c.from_unit = p_serving_unit and c.to_unit = v_food.serving_unit then c.factor
    else 1 / c.factor
  end
  into v_factor
  from public.food_item_conversions c
  where c.user_id = p_user_id
    and c.food_item_id = v_food.id
    and (
      (c.from_unit = p_serving_unit and c.to_unit = v_food.serving_unit)
      or
      (c.from_unit = v_food.serving_unit and c.to_unit = p_serving_unit)
    )
  limit 1;

  if v_factor is null then
    return null;
  end if;

  return (p_quantity * p_serving_amount * v_factor) / v_food.serving_amount;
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
begin
  select * into v_item
  from public.meal_draft_items
  where id = p_item_id
    and user_id = p_user_id;

  if v_item.id is null or v_item.food_item_id is null then
    update public.meal_draft_items
    set calories = 0, protein_g = 0, carbs_g = 0, fat_g = 0, fiber_g = 0
    where id = p_item_id
      and user_id = p_user_id;
    return;
  end if;

  select * into v_food
  from public.food_items
  where id = v_item.food_item_id
    and user_id = p_user_id
    and archived = false;

  v_factor := private.health_item_factor(
    p_user_id, v_item.food_item_id, v_item.quantity, v_item.serving_amount, v_item.serving_unit
  );

  if v_food.id is null or v_factor is null then
    update public.meal_draft_items
    set calories = 0, protein_g = 0, carbs_g = 0, fat_g = 0, fiber_g = 0
    where id = p_item_id
      and user_id = p_user_id;
    return;
  end if;

  update public.meal_draft_items
  set calories = round(v_food.calories * v_factor, 4),
      protein_g = round(v_food.protein_g * v_factor, 4),
      carbs_g = round(v_food.carbs_g * v_factor, 4),
      fat_g = round(v_food.fat_g * v_factor, 4),
      fiber_g = round(v_food.fiber_g * v_factor, 4)
  where id = p_item_id
    and user_id = p_user_id;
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
    order by name, id
  loop
    v_reason := v_item.food_item_draft->>'reason';
    if v_item.food_item_id is null then
      return coalesce(v_reason, 'unresolved_item');
    end if;

    select * into v_food
    from public.food_items
    where id = v_item.food_item_id
      and user_id = p_user_id
      and archived = false;

    if v_food.id is null then
      return 'food_unavailable';
    end if;

    if private.health_item_factor(
      p_user_id, v_item.food_item_id, v_item.quantity, v_item.serving_amount, v_item.serving_unit
    ) is null then
      return 'missing_unit_conversion';
    end if;
  end loop;

  return null;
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

  select * into v_draft
  from public.meal_drafts
  where id = p_draft_id
    and user_id = p_user_id;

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
          'resolved', items.food_item_id is not null,
          'reason', items.food_item_draft->>'reason',
          'candidates', coalesce(items.food_item_draft->'candidates', '[]'::jsonb)
        )
        order by items.name, items.id
      )
      from public.meal_draft_items items
      where items.meal_draft_id = v_draft.id
        and items.user_id = p_user_id
    ), '[]'::jsonb)
  );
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
  v_package_id uuid;
  v_item_id uuid;
  v_quantity numeric;
  v_serving_amount numeric;
  v_serving_unit text;
begin
  if p_items is null or pg_catalog.jsonb_typeof(p_items) <> 'array' then
    raise exception 'draft items must be an array';
  end if;

  delete from public.meal_draft_items
  where meal_draft_id = p_draft_id
    and user_id = p_user_id;

  for v_item in
    select value from pg_catalog.jsonb_array_elements(p_items)
  loop
    v_food_id := nullif(v_item->>'food_item_id', '')::uuid;
    v_package_id := nullif(v_item->>'matched_package_id', '')::uuid;
    v_quantity := coalesce((v_item->>'quantity')::numeric, 1);
    v_serving_amount := coalesce((v_item->>'serving_amount')::numeric, 1);
    v_serving_unit := coalesce(v_item->>'serving_unit', 'unit');

    if v_quantity <= 0 or v_serving_amount <= 0 then
      raise exception 'quantity must be positive';
    end if;

    if v_serving_unit not in ('unit', 'gram', 'ml', 'cup', 'slice', 'scoop') then
      raise exception 'invalid serving_unit';
    end if;

    if v_food_id is not null and not exists (
      select 1 from public.food_items
      where id = v_food_id and user_id = p_user_id
    ) then
      raise exception 'food item not found';
    end if;

    if v_package_id is not null and not exists (
      select 1 from public.meal_packages
      where id = v_package_id and user_id = p_user_id
    ) then
      raise exception 'package not found';
    end if;

    insert into public.meal_draft_items (
      user_id, meal_draft_id, food_item_id, food_item_draft, name,
      quantity, serving_amount, serving_unit, confidence
    ) values (
      p_user_id,
      p_draft_id,
      v_food_id,
      pg_catalog.jsonb_build_object(
        'match_stage', v_item->>'match_stage',
        'resolved', v_food_id is not null,
        'reason', v_item->>'reason',
        'candidates', coalesce(v_item->'candidates', '[]'::jsonb)
      ),
      coalesce(nullif(v_item->>'name', ''), 'פריט'),
      v_quantity,
      v_serving_amount,
      v_serving_unit,
      nullif(v_item->>'confidence', '')::numeric
    )
    returning id into v_item_id;

    perform private.health_apply_preview(p_user_id, v_item_id);
  end loop;
end;
$$;

create or replace function private.health_load_catalog(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.health_require_user(p_user_id);

  return pg_catalog.jsonb_build_object(
    'foods', coalesce((
      select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'id', f.id,
        'name', f.name,
        'serving_amount', f.serving_amount,
        'serving_unit', f.serving_unit,
        'archived', f.archived
      ) order by f.name)
      from public.food_items f
      where f.user_id = p_user_id
    ), '[]'::jsonb),
    'conversions', coalesce((
      select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'food_item_id', c.food_item_id,
        'from_unit', c.from_unit,
        'to_unit', c.to_unit,
        'factor', c.factor
      ))
      from public.food_item_conversions c
      where c.user_id = p_user_id
    ), '[]'::jsonb),
    'aliases', coalesce((
      select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'alias', a.alias,
        'alias_normalized', a.alias_normalized,
        'target_type', a.target_type,
        'food_item_id', a.food_item_id,
        'meal_package_id', a.meal_package_id
      ))
      from public.food_aliases a
      where a.user_id = p_user_id
    ), '[]'::jsonb),
    'packages', coalesce((
      select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'id', p.id,
        'name', p.name,
        'meal_type', p.meal_type,
        'archived', p.archived,
        'items', coalesce((
          select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
            'food_item_id', i.food_item_id,
            'quantity', i.quantity,
            'serving_amount', i.serving_amount,
            'serving_unit', i.serving_unit,
            'name', f.name
          ) order by i.sort_order)
          from public.meal_package_items i
          join public.food_items f
            on f.id = i.food_item_id
           and f.user_id = p_user_id
          where i.package_id = p.id
            and i.user_id = p_user_id
        ), '[]'::jsonb)
      ) order by p.name)
      from public.meal_packages p
      where p.user_id = p_user_id
    ), '[]'::jsonb),
    'history', coalesce((
      select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'name_snapshot', li.name_snapshot,
        'food_item_id', li.food_item_id,
        'eaten_at', l.eaten_at
      ) order by l.eaten_at desc)
      from public.meal_log_items li
      join public.meal_logs l
        on l.id = li.meal_log_id
       and l.user_id = p_user_id
      where li.user_id = p_user_id
        and li.food_item_id is not null
        and l.eaten_at >= timezone('utc', now()) - interval '30 days'
    ), '[]'::jsonb)
  );
end;
$$;

create or replace function private.health_read_draft(
  p_user_id uuid,
  p_draft_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.health_require_user(p_user_id);
  return private.health_draft_payload(p_user_id, p_draft_id);
end;
$$;

create or replace function private.health_create_draft(
  p_user_id uuid,
  p_name text,
  p_meal_type text,
  p_meal_type_source text,
  p_eaten_at timestamptz,
  p_raw_text text,
  p_matched_package_id uuid,
  p_confidence numeric,
  p_items jsonb
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_draft_id uuid;
begin
  perform private.health_require_user(p_user_id);

  if p_name is null or pg_catalog.btrim(p_name) = '' then
    raise exception 'draft name is required';
  end if;
  if p_meal_type is not null
     and p_meal_type not in ('breakfast', 'snack', 'lunch', 'dinner', 'other') then
    raise exception 'invalid meal_type';
  end if;
  if p_meal_type_source is null
     or p_meal_type_source not in ('package', 'user', 'time_suggestion') then
    raise exception 'invalid meal_type_source';
  end if;
  if p_matched_package_id is not null and not exists (
    select 1 from public.meal_packages
    where id = p_matched_package_id and user_id = p_user_id
  ) then
    raise exception 'package not found';
  end if;

  insert into public.meal_drafts (
    user_id, name, meal_type, meal_type_source, eaten_at, source, raw_text,
    confidence, matched_package_id, status, requires_confirmation
  ) values (
    p_user_id,
    pg_catalog.btrim(p_name),
    p_meal_type,
    p_meal_type_source,
    coalesce(p_eaten_at, timezone('utc', now())),
    'manual',
    p_raw_text,
    p_confidence,
    p_matched_package_id,
    'open',
    true
  )
  returning id into v_draft_id;

  perform private.health_replace_draft_items(p_user_id, v_draft_id, p_items);
  return private.health_draft_payload(p_user_id, v_draft_id);
end;
$$;

create or replace function private.health_update_draft(
  p_user_id uuid,
  p_draft_id uuid,
  p_name text,
  p_meal_type text,
  p_meal_type_source text,
  p_eaten_at timestamptz,
  p_matched_package_id uuid,
  p_confidence numeric,
  p_items jsonb
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_draft public.meal_drafts%rowtype;
begin
  perform private.health_require_user(p_user_id);

  select * into v_draft
  from public.meal_drafts
  where id = p_draft_id
    and user_id = p_user_id
  for update;

  if v_draft.id is null then
    raise exception 'draft not found';
  end if;
  if v_draft.status <> 'open' then
    raise exception 'draft_not_open';
  end if;
  if p_meal_type is not null
     and p_meal_type not in ('breakfast', 'snack', 'lunch', 'dinner', 'other') then
    raise exception 'invalid meal_type';
  end if;
  if p_meal_type_source is not null
     and p_meal_type_source not in ('package', 'user', 'time_suggestion') then
    raise exception 'invalid meal_type_source';
  end if;
  if p_matched_package_id is not null and not exists (
    select 1 from public.meal_packages
    where id = p_matched_package_id and user_id = p_user_id
  ) then
    raise exception 'package not found';
  end if;

  update public.meal_drafts
  set name = coalesce(nullif(pg_catalog.btrim(p_name), ''), name),
      meal_type = coalesce(p_meal_type, meal_type),
      meal_type_source = coalesce(p_meal_type_source, meal_type_source),
      eaten_at = coalesce(p_eaten_at, eaten_at),
      matched_package_id = p_matched_package_id,
      confidence = coalesce(p_confidence, confidence),
      requires_confirmation = true
  where id = p_draft_id
    and user_id = p_user_id
    and status = 'open';

  if p_items is not null then
    perform private.health_replace_draft_items(p_user_id, p_draft_id, p_items);
  end if;

  return private.health_draft_payload(p_user_id, p_draft_id);
end;
$$;

create or replace function private.health_discard_draft(
  p_user_id uuid,
  p_draft_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_draft public.meal_drafts%rowtype;
begin
  perform private.health_require_user(p_user_id);

  select * into v_draft
  from public.meal_drafts
  where id = p_draft_id
    and user_id = p_user_id
  for update;

  if v_draft.id is null then
    raise exception 'draft not found';
  end if;
  if v_draft.status <> 'open' then
    raise exception 'draft_not_open';
  end if;

  update public.meal_drafts
  set status = 'discarded'
  where id = p_draft_id
    and user_id = p_user_id
    and status = 'open';

  return pg_catalog.jsonb_build_object(
    'draft_id', p_draft_id,
    'status', 'discarded'
  );
end;
$$;

create or replace function private.health_commit_draft(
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
begin
  perform private.health_require_user(p_user_id);

  select * into v_draft
  from public.meal_drafts
  where id = p_draft_id
    and user_id = p_user_id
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
    where logs.id = v_draft.committed_meal_log_id
      and logs.user_id = p_user_id;

    if v_meal is null then
      return pg_catalog.jsonb_build_object('ok', false, 'error', 'commit_state_invalid');
    end if;

    v_suggestion := v_draft.commit_package_suggestion;
    if v_suggestion is not null then
      select * into v_stats
      from public.meal_pattern_stats
      where user_id = p_user_id
        and pattern_key = v_suggestion->>'pattern_key';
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
    )
    into v_day
    from public.meal_logs
    where user_id = p_user_id
      and eaten_on = (v_meal->>'eaten_on')::date;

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

  perform 1
  from public.meal_draft_items
  where meal_draft_id = p_draft_id
    and user_id = p_user_id
  for update;

  v_reason := private.health_draft_block_reason(p_user_id, p_draft_id);
  if v_reason is not null then
    return pg_catalog.jsonb_build_object(
      'ok', false,
      'error', 'cannot_commit',
      'block_reason', v_reason,
      'draft', private.health_draft_payload(p_user_id, p_draft_id)
    );
  end if;

  for v_item in
    select * from public.meal_draft_items
    where meal_draft_id = p_draft_id
      and user_id = p_user_id
  loop
    select * into v_food
    from public.food_items
    where id = v_item.food_item_id
      and user_id = p_user_id
      and archived = false;

    v_factor := private.health_item_factor(
      p_user_id, v_item.food_item_id, v_item.quantity, v_item.serving_amount, v_item.serving_unit
    );

    if v_food.id is null
       or v_factor is null
       or round(v_food.calories * v_factor, 4) <> round(v_item.calories, 4)
       or round(v_food.protein_g * v_factor, 4) <> round(v_item.protein_g, 4)
       or round(v_food.carbs_g * v_factor, 4) <> round(v_item.carbs_g, 4)
       or round(v_food.fat_g * v_factor, 4) <> round(v_item.fat_g, 4)
       or round(v_food.fiber_g * v_factor, 4) <> round(v_item.fiber_g, 4) then
      v_changed := true;
    end if;

    perform private.health_apply_preview(p_user_id, v_item.id);

    v_items := v_items || pg_catalog.jsonb_build_array(
      pg_catalog.jsonb_build_object(
        'food_item_id', v_item.food_item_id,
        'quantity', v_item.quantity,
        'serving_amount', v_item.serving_amount,
        'serving_unit', v_item.serving_unit
      )
    );
  end loop;

  if v_changed then
    return pg_catalog.jsonb_build_object(
      'ok', false,
      'error', 'draft_changed',
      'draft', private.health_draft_payload(p_user_id, p_draft_id)
    );
  end if;

  v_commit := private.health_commit_items(
    v_draft.name,
    case when v_draft.matched_package_id is null then 'manual' else 'package' end,
    v_draft.eaten_at,
    v_draft.meal_type,
    v_draft.matched_package_id,
    v_items,
    coalesce(v_draft.confidence, 1),
    p_user_id
  );

  v_meal := v_commit->'meal_log';
  v_pattern := v_meal->>'pattern_key';

  select * into v_stats
  from public.meal_pattern_stats
  where user_id = p_user_id
    and pattern_key = v_pattern
  for update;

  if v_draft.matched_package_id is not null then
    update public.meal_pattern_stats
    set saved_package_id = coalesce(saved_package_id, v_draft.matched_package_id)
    where user_id = p_user_id
      and pattern_key = v_pattern;
  elsif v_stats.saved_package_id is null
     and (
       (v_stats.occurrence_count = 1 and v_stats.last_suggested_count < 1)
       or
       (v_stats.occurrence_count = 4 and v_stats.last_suggested_count < 4)
     ) then
    v_suggestion := pg_catalog.jsonb_build_object(
      'pattern_key', v_pattern,
      'occurrence_count', v_stats.occurrence_count,
      'prompt', 'save_as_package'
    );
    update public.meal_pattern_stats
    set last_suggested_count = v_stats.occurrence_count,
        suggested_at = timezone('utc', now())
    where user_id = p_user_id
      and pattern_key = v_pattern;
  end if;

  update public.meal_drafts
  set status = 'confirmed',
      committed_meal_log_id = (v_meal->>'id')::uuid,
      commit_package_suggestion = v_suggestion,
      requires_confirmation = true
  where id = p_draft_id
    and user_id = p_user_id
    and status = 'open';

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

create or replace function private.health_mark_pattern_suggestion(
  p_user_id uuid,
  p_pattern_key text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_stats public.meal_pattern_stats%rowtype;
begin
  perform private.health_require_user(p_user_id);

  update public.meal_pattern_stats
  set dismissed = true
  where user_id = p_user_id
    and pattern_key = p_pattern_key
  returning * into v_stats;

  if v_stats.id is null then
    raise exception 'pattern not found';
  end if;

  return pg_catalog.jsonb_build_object(
    'pattern_key', v_stats.pattern_key,
    'dismissed', true
  );
end;
$$;

create or replace function private.health_link_saved_package(
  p_user_id uuid,
  p_pattern_key text,
  p_package_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_stats public.meal_pattern_stats%rowtype;
begin
  perform private.health_require_user(p_user_id);

  if not exists (
    select 1 from public.meal_packages
    where id = p_package_id
      and user_id = p_user_id
  ) then
    raise exception 'package not found';
  end if;

  select * into v_stats
  from public.meal_pattern_stats
  where user_id = p_user_id
    and pattern_key = p_pattern_key
  for update;

  if v_stats.id is null then
    raise exception 'pattern not found';
  end if;

  if v_stats.saved_package_id is not null
     and v_stats.saved_package_id <> p_package_id then
    return pg_catalog.jsonb_build_object(
      'ok', false,
      'error', 'package_link_conflict'
    );
  end if;

  if v_stats.saved_package_id is null then
    update public.meal_pattern_stats
    set saved_package_id = p_package_id
    where user_id = p_user_id
      and pattern_key = p_pattern_key
      and saved_package_id is null;
  end if;

  return pg_catalog.jsonb_build_object(
    'ok', true,
    'pattern_key', p_pattern_key,
    'saved_package_id', p_package_id,
    'linked', true
  );
end;
$$;

revoke all on schema private from public, anon, authenticated;
grant usage on schema private to service_role;

revoke all on function private.health_commit_items(text, text, timestamptz, text, uuid, jsonb, numeric, uuid) from public, anon, authenticated;
revoke all on function private.health_require_user(uuid) from public, anon, authenticated, service_role;
revoke all on function private.health_item_factor(uuid, uuid, numeric, numeric, text) from public, anon, authenticated, service_role;
revoke all on function private.health_apply_preview(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function private.health_draft_block_reason(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function private.health_draft_payload(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function private.health_replace_draft_items(uuid, uuid, jsonb) from public, anon, authenticated, service_role;

revoke all on function private.health_load_catalog(uuid) from public, anon, authenticated;
revoke all on function private.health_read_draft(uuid, uuid) from public, anon, authenticated;
revoke all on function private.health_create_draft(uuid, text, text, text, timestamptz, text, uuid, numeric, jsonb) from public, anon, authenticated;
revoke all on function private.health_update_draft(uuid, uuid, text, text, text, timestamptz, uuid, numeric, jsonb) from public, anon, authenticated;
revoke all on function private.health_discard_draft(uuid, uuid) from public, anon, authenticated;
revoke all on function private.health_commit_draft(uuid, uuid) from public, anon, authenticated;
revoke all on function private.health_mark_pattern_suggestion(uuid, text) from public, anon, authenticated;
revoke all on function private.health_link_saved_package(uuid, text, uuid) from public, anon, authenticated;

grant execute on function private.health_load_catalog(uuid) to service_role;
grant execute on function private.health_read_draft(uuid, uuid) to service_role;
grant execute on function private.health_create_draft(uuid, text, text, text, timestamptz, text, uuid, numeric, jsonb) to service_role;
grant execute on function private.health_update_draft(uuid, uuid, text, text, text, timestamptz, uuid, numeric, jsonb) to service_role;
grant execute on function private.health_discard_draft(uuid, uuid) to service_role;
grant execute on function private.health_commit_draft(uuid, uuid) to service_role;
grant execute on function private.health_mark_pattern_suggestion(uuid, text) to service_role;
grant execute on function private.health_link_saved_package(uuid, text, uuid) to service_role;
