-- Health upgrade: library metadata, personal preferences, and editing,
-- duplicating or deleting a logged meal through the existing draft flow.
-- Additive only. Do not apply to Production without a separate approval.

alter table public.food_items
  add column if not exists category text check (category is null or char_length(category) <= 40),
  add column if not exists barcode text check (barcode is null or barcode ~ '^[0-9]{6,14}$'),
  add column if not exists image_url text check (image_url is null or (image_url ~ '^https://' and char_length(image_url) <= 500)),
  -- Amount the user usually eats, in serving_unit. Null means one base serving.
  add column if not exists default_amount numeric check (default_amount is null or default_amount > 0);

create index if not exists food_items_user_barcode_idx
  on public.food_items (user_id, barcode) where barcode is not null;

alter table public.meal_drafts
  add column if not exists replaces_meal_log_id uuid,
  add constraint meal_drafts_replaces_meal_fk
    foreign key (user_id, replaces_meal_log_id)
    references public.meal_logs (user_id, id) on delete set null (replaces_meal_log_id);

create index if not exists meal_drafts_replaces_meal_idx
  on public.meal_drafts (user_id, replaces_meal_log_id) where replaces_meal_log_id is not null;

-- Keeps the order items were entered in; created_at used to tie inside one transaction.
alter table public.meal_log_items alter column created_at set default clock_timestamp();

-- Last question asked in Telegram, so a short follow-up keeps its context.
alter table public.health_telegram_links
  add column if not exists agent_context jsonb,
  add column if not exists agent_context_at timestamptz;

create table if not exists public.health_preferences (
  user_id uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  priority_metrics text[] not null default '{calories,protein,fiber}'
    check (priority_metrics <@ array['calories', 'protein', 'fiber', 'carbs', 'fat']
      and cardinality(priority_metrics) between 1 and 5),
  excluded_foods text[] not null default '{}' check (cardinality(excluded_foods) <= 30),
  insights_enabled boolean not null default true,
  reminder_hour smallint check (reminder_hour is null or reminder_hour between 0 and 23),
  updated_at timestamptz not null default timezone('utc', now())
);

alter table public.health_preferences enable row level security;
revoke all on table public.health_preferences from public, anon, authenticated;
grant select, insert, update on table public.health_preferences to authenticated;
grant select, insert, update, delete on table public.health_preferences to service_role;
create policy health_preferences_select on public.health_preferences
  for select to authenticated using ((select auth.uid()) = user_id);
create policy health_preferences_insert on public.health_preferences
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy health_preferences_update on public.health_preferences
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
create trigger health_preferences_updated_at before update on public.health_preferences
  for each row execute function public.health_set_updated_at();

CREATE OR REPLACE FUNCTION private.health_draft_payload(p_user_id uuid, p_draft_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    'replaces_meal_log_id', v_draft.replaces_meal_log_id,
    'revision', v_draft.revision,
    'telegram_bot_id', v_draft.telegram_bot_id,
    'telegram_chat_id', v_draft.telegram_chat_id,
    'telegram_message_id', v_draft.telegram_message_id,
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
          'values_verified', items.values_verified,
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
$function$;

CREATE OR REPLACE FUNCTION private.health_load_catalog(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform private.health_require_user(p_user_id);

  return pg_catalog.jsonb_build_object(
    'foods', coalesce((
      select pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
        'id', f.id,
        'name', f.name,
        'serving_amount', f.serving_amount,
        'serving_unit', f.serving_unit,
        'archived', f.archived,
        'default_amount', f.default_amount,
        'verified', f.source <> 'ai_estimate' or f.is_verified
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
$function$;

CREATE OR REPLACE FUNCTION private.health_commit_items(p_name text, p_source text, p_eaten_at timestamp with time zone, p_meal_type text, p_package_id uuid, p_items jsonb, p_confidence numeric DEFAULT 1, p_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
        user_id, meal_log_id, food_item_id, name_snapshot, brand_snapshot, assumptions, estimated_weight_g,
        quantity, serving_amount, serving_unit,
        calories, protein_g, carbs_g, fat_g, fiber_g,
        estimated, confidence, nutrition_source
      ) values (
        v_user, v_log.id, v_food.id, v_food.name, v_food.brand, coalesce(v_food.assumptions, '{}'), v_food.estimated_weight_g,
        v_quantity, v_serving_amount, v_serving_unit,
        round(v_food.calories * v_factor, 4),
        round(v_food.protein_g * v_factor, 4),
        round(v_food.carbs_g * v_factor, 4),
        round(v_food.fat_g * v_factor, 4),
        round(v_food.fiber_g * v_factor, 4),
        v_food.source = 'ai_estimate' and not v_food.is_verified, p_confidence,
        case when v_food.source = 'ai_estimate' then 'ai_estimate' else 'catalog' end
      );
    end if;

    if v_food.id is not null then
      update public.food_items
      set usage_count = usage_count + 1, last_used_at = greatest(last_used_at, v_eaten_at)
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
      last_eaten_at = greatest(public.meal_pattern_stats.last_eaten_at, excluded.last_eaten_at),
      last_meal_log_id = case when excluded.last_eaten_at >= public.meal_pattern_stats.last_eaten_at
        or public.meal_pattern_stats.last_meal_log_id is null
        then excluded.last_meal_log_id else public.meal_pattern_stats.last_meal_log_id end;

  if p_package_id is not null then
    update public.meal_packages
    set usage_count = usage_count + 1, last_used_at = greatest(last_used_at, v_eaten_at)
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
$function$;


-- Builds a draft from a logged meal. 'edit' keeps the logged values;
-- 'duplicate' prefers the current library values when they can be applied.
create or replace function public.health_draft_from_meal(
  p_user_id uuid,
  p_meal_log_id uuid,
  p_mode text,
  p_eaten_at timestamptz default null,
  p_source text default 'manual',
  p_telegram_bot_id text default null,
  p_telegram_chat_id text default null,
  p_telegram_message_id text default null
) returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_meal public.meal_logs%rowtype;
  v_item public.meal_log_items%rowtype;
  v_food public.food_items%rowtype;
  v_factor numeric;
  v_live boolean;
  v_items jsonb := '[]'::jsonb;
  v_draft jsonb;
  v_existing uuid;
  v_package uuid;
begin
  perform private.health_require_user(p_user_id);
  if p_mode not in ('edit', 'duplicate') then
    raise exception 'invalid mode';
  end if;

  select * into v_meal from public.meal_logs
  where id = p_meal_log_id and user_id = p_user_id
  for update;
  if v_meal.id is null then
    raise exception 'meal not found';
  end if;

  if p_mode = 'edit' then
    select id into v_existing from public.meal_drafts
    where user_id = p_user_id and replaces_meal_log_id = v_meal.id and status = 'open'
    order by created_at desc limit 1;
    if v_existing is not null then
      if p_telegram_chat_id is null then
        return private.health_draft_payload(p_user_id, v_existing);
      end if;
      update public.meal_drafts set status = 'discarded'
      where user_id = p_user_id and replaces_meal_log_id = v_meal.id and status = 'open';
    end if;
  end if;

  for v_item in
    select * from public.meal_log_items
    where meal_log_id = v_meal.id and user_id = p_user_id
    order by created_at, id
  loop
    v_food := null;
    if v_item.food_item_id is not null then
      select * into v_food from public.food_items
      where id = v_item.food_item_id and user_id = p_user_id and archived = false;
    end if;
    if v_food.id is null and p_mode = 'duplicate' then
      v_food := private.health_find_food(p_user_id, v_item.name_snapshot, v_item.brand_snapshot);
    end if;
    v_factor := case when v_food.id is null then null else private.health_item_factor(
      p_user_id, v_food.id, v_item.quantity, v_item.serving_amount, v_item.serving_unit) end;
    v_live := v_factor is not null and (
      (p_mode = 'duplicate' and v_item.nutrition_source is distinct from 'manual')
      or (round(v_food.calories * v_factor, 4) = round(v_item.calories, 4)
        and round(v_food.protein_g * v_factor, 4) = round(v_item.protein_g, 4)
        and round(v_food.carbs_g * v_factor, 4) = round(v_item.carbs_g, 4)
        and round(v_food.fat_g * v_factor, 4) = round(v_item.fat_g, 4)
        and round(v_food.fiber_g * v_factor, 4) = round(v_item.fiber_g, 4)
        and (v_food.source = 'ai_estimate' and not v_food.is_verified) = v_item.estimated)
    );

    v_items := v_items || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
      'food_item_id', v_food.id,
      'name', v_item.name_snapshot,
      'brand', v_item.brand_snapshot,
      'quantity', v_item.quantity,
      'serving_amount', v_item.serving_amount,
      'serving_unit', v_item.serving_unit,
      'match_stage', 'history',
      'confidence', v_item.confidence,
      'assumptions', to_jsonb(v_item.assumptions),
      'estimated_weight_g', v_item.estimated_weight_g,
      'nutrition_source', case when v_live then 'history' else 'manual' end,
      'values_verified', not v_live and not v_item.estimated,
      'base_serving_amount', v_item.quantity * v_item.serving_amount,
      'base_serving_unit', v_item.serving_unit,
      'base_calories', v_item.calories,
      'base_protein_g', v_item.protein_g,
      'base_carbs_g', v_item.carbs_g,
      'base_fat_g', v_item.fat_g,
      'base_fiber_g', v_item.fiber_g
    ));
  end loop;

  select id into v_package from public.meal_packages
  where id = v_meal.package_id and user_id = p_user_id and archived = false;

  v_draft := private.health_create_draft(
    p_user_id, v_meal.name, v_meal.meal_type, 'user',
    case when p_mode = 'edit' then v_meal.eaten_at else coalesce(p_eaten_at, timezone('utc', now())) end,
    null, v_package, v_meal.confidence, v_items, p_source,
    p_telegram_bot_id, p_telegram_chat_id, p_telegram_message_id
  );
  if p_mode = 'edit' then
    update public.meal_drafts set replaces_meal_log_id = v_meal.id
    where id = (v_draft->>'id')::uuid and user_id = p_user_id;
  end if;
  return private.health_draft_payload(p_user_id, (v_draft->>'id')::uuid);
end;
$$;

-- Reverses the usage counters that private.health_commit_items raised.
create or replace function private.health_uncount_meal(p_user_id uuid, p_meal_log_id uuid)
returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_meal public.meal_logs%rowtype;
begin
  select * into v_meal from public.meal_logs where id = p_meal_log_id and user_id = p_user_id;
  update public.food_items f
  set usage_count = greatest(f.usage_count - used.n, 0)
  from (
    select food_item_id, count(*)::integer as n from public.meal_log_items
    where meal_log_id = p_meal_log_id and user_id = p_user_id and food_item_id is not null
    group by food_item_id
  ) used
  where f.id = used.food_item_id and f.user_id = p_user_id;
  update public.meal_pattern_stats
  set occurrence_count = greatest(occurrence_count - 1, 0)
  where user_id = p_user_id and pattern_key = v_meal.pattern_key;
  if v_meal.package_id is not null then
    update public.meal_packages set usage_count = greatest(usage_count - 1, 0)
    where id = v_meal.package_id and user_id = p_user_id;
  end if;
end;
$$;

-- Commits through the existing path. An edit draft then moves the result
-- onto the original meal, so its id, source and photo survive.
create or replace function private.health_commit_or_replace(
  p_user_id uuid, p_draft_id uuid, p_save_item_ids uuid[], p_accept_links jsonb
) returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_draft public.meal_drafts%rowtype;
  v_old public.meal_logs%rowtype;
  v_new public.meal_logs%rowtype;
  v_result jsonb;
  v_day jsonb;
  v_unverified uuid[];
  v_before public.meal_log_items[];
begin
  select * into v_draft from public.meal_drafts
  where id = p_draft_id and user_id = p_user_id for update;

  if v_draft.replaces_meal_log_id is not null and v_draft.status = 'open' then
    select * into v_old from public.meal_logs
    where id = v_draft.replaces_meal_log_id and user_id = p_user_id for update;
  end if;

  -- A snapshot carried over from a logged meal says nothing about whether
  -- today's library values are verified.
  select array_agg(f.id) into v_unverified
  from public.meal_draft_items d
  join public.food_items f on f.id = d.food_item_id and f.user_id = p_user_id
  where d.meal_draft_id = p_draft_id and d.user_id = p_user_id
    and d.nutrition_source = 'manual' and d.food_item_draft->>'match_stage' = 'history'
    and f.source = 'ai_estimate' and not f.is_verified;

  v_result := private.health_commit_draft(p_user_id, p_draft_id, p_save_item_ids, p_accept_links);
  if not coalesce((v_result->>'ok')::boolean, false)
     or coalesce((v_result->>'idempotent_replay')::boolean, false) then
    return v_result;
  end if;

  if v_unverified is not null then
    update public.food_items set is_verified = false
    where user_id = p_user_id and id = any (v_unverified);
  end if;

  select * into v_new from public.meal_logs
  where id = (v_result->'meal_log'->>'id')::uuid and user_id = p_user_id;

  if v_old.id is null then
    if v_draft.source in ('agent', 'telegram_text', 'telegram_image') and v_new.source = 'manual' then
      update public.meal_logs set source = v_draft.source where id = v_new.id and user_id = p_user_id;
      v_result := pg_catalog.jsonb_set(v_result, '{meal_log,source}', to_jsonb(v_draft.source));
    end if;
    return v_result;
  end if;

  -- Items the user did not rewrite keep their original source and link.
  select array_agg(o) into v_before from public.meal_log_items o
  where o.meal_log_id = v_old.id and o.user_id = p_user_id;
  update public.meal_log_items n set
    nutrition_source = o.nutrition_source,
    food_item_id = coalesce(n.food_item_id, o.food_item_id)
  from unnest(v_before) o
  where n.meal_log_id = v_new.id and n.user_id = p_user_id
    and n.name_snapshot = o.name_snapshot and n.serving_unit = o.serving_unit
    and n.estimated = o.estimated
    and abs(n.calories / (n.quantity * n.serving_amount) - o.calories / (o.quantity * o.serving_amount)) < 0.01
    and abs(n.protein_g / (n.quantity * n.serving_amount) - o.protein_g / (o.quantity * o.serving_amount)) < 0.01
    and abs(n.carbs_g / (n.quantity * n.serving_amount) - o.carbs_g / (o.quantity * o.serving_amount)) < 0.01
    and abs(n.fat_g / (n.quantity * n.serving_amount) - o.fat_g / (o.quantity * o.serving_amount)) < 0.01
    and abs(n.fiber_g / (n.quantity * n.serving_amount) - o.fiber_g / (o.quantity * o.serving_amount)) < 0.01;

  perform private.health_uncount_meal(p_user_id, v_old.id);
  update public.food_items f set usage_count = f.usage_count + 1
  from public.meal_log_items n join public.food_items a on a.id = n.food_item_id and a.archived
  where n.meal_log_id = v_new.id and n.user_id = p_user_id and f.id = n.food_item_id and f.user_id = p_user_id;
  delete from public.meal_log_items where meal_log_id = v_old.id and user_id = p_user_id;
  update public.meal_log_items set meal_log_id = v_old.id
  where meal_log_id = v_new.id and user_id = p_user_id;
  if v_new.package_id is null and v_old.package_id is not null then
    update public.meal_packages set usage_count = usage_count + 1
    where id = v_old.package_id and user_id = p_user_id;
  end if;
  update public.meal_logs set
    eaten_at = v_new.eaten_at, eaten_on = v_new.eaten_on, meal_type = v_new.meal_type,
    name = v_new.name, package_id = coalesce(v_new.package_id, v_old.package_id), pattern_key = v_new.pattern_key,
    total_calories = v_new.total_calories, total_protein_g = v_new.total_protein_g,
    total_carbs_g = v_new.total_carbs_g, total_fat_g = v_new.total_fat_g,
    total_fiber_g = v_new.total_fiber_g
  where id = v_old.id and user_id = p_user_id
  returning * into v_old;
  update public.meal_pattern_stats set last_meal_log_id = v_old.id
  where user_id = p_user_id and last_meal_log_id = v_new.id;
  update public.meal_drafts set committed_meal_log_id = null
  where user_id = p_user_id and committed_meal_log_id = v_old.id;
  update public.meal_drafts set committed_meal_log_id = v_old.id, commit_package_suggestion = null
  where id = p_draft_id and user_id = p_user_id;
  delete from public.meal_logs where id = v_new.id and user_id = p_user_id;

  select pg_catalog.jsonb_build_object(
    'calories', coalesce(sum(total_calories), 0),
    'protein_g', coalesce(sum(total_protein_g), 0),
    'carbs_g', coalesce(sum(total_carbs_g), 0),
    'fat_g', coalesce(sum(total_fat_g), 0),
    'fiber_g', coalesce(sum(total_fiber_g), 0)
  ) into v_day
  from public.meal_logs where user_id = p_user_id and eaten_on = v_old.eaten_on;

  return v_result || pg_catalog.jsonb_build_object(
    'meal_log', to_jsonb(v_old), 'day_totals', v_day,
    'package_suggestion', null, 'replaced', true);
end;
$$;

create or replace function public.health_commit_draft(
  p_user_id uuid, p_draft_id uuid, p_save_item_ids uuid[] default '{}'::uuid[],
  p_accept_links jsonb default '[]'::jsonb
) returns jsonb
language sql
security definer
set search_path to ''
as $$
  select private.health_commit_or_replace(p_user_id, p_draft_id, p_save_item_ids, p_accept_links);
$$;

create or replace function public.health_commit_telegram_draft(p_user_id uuid, p_draft_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
begin
  return private.health_commit_or_replace(p_user_id, p_draft_id, '{}'::uuid[], '[]'::jsonb);
end;
$$;

-- Removes one logged meal at the user's request. Its drafts are closed so a
-- replayed commit cannot bring the meal back.
create or replace function public.health_delete_meal(p_user_id uuid, p_meal_log_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
begin
  perform private.health_require_user(p_user_id);
  perform 1 from public.meal_drafts
  where user_id = p_user_id
    and (committed_meal_log_id = p_meal_log_id or replaces_meal_log_id = p_meal_log_id)
  for update;
  perform 1 from public.meal_logs where id = p_meal_log_id and user_id = p_user_id for update;
  if not found then
    return pg_catalog.jsonb_build_object('ok', true, 'deleted', false);
  end if;
  perform private.health_uncount_meal(p_user_id, p_meal_log_id);
  update public.meal_drafts set status = 'discarded', committed_meal_log_id = null
  where user_id = p_user_id
    and (committed_meal_log_id = p_meal_log_id
      or (replaces_meal_log_id = p_meal_log_id and status = 'open'));
  delete from public.meal_logs where id = p_meal_log_id and user_id = p_user_id;
  return pg_catalog.jsonb_build_object('ok', true, 'deleted', true);
end;
$$;

revoke all on function private.health_uncount_meal(uuid, uuid) from public, anon, authenticated, service_role;
revoke all on function private.health_commit_or_replace(uuid, uuid, uuid[], jsonb) from public, anon, authenticated, service_role;
revoke all on function public.health_draft_from_meal(uuid, uuid, text, timestamptz, text, text, text, text) from public, anon, authenticated;
revoke all on function public.health_delete_meal(uuid, uuid) from public, anon, authenticated;
grant execute on function public.health_draft_from_meal(uuid, uuid, text, timestamptz, text, text, text, text) to service_role;
grant execute on function public.health_delete_meal(uuid, uuid) to service_role;

-- One row per client request, so a retried or doubled write runs once.
create table if not exists private.health_requests (
  user_id uuid not null references auth.users (id) on delete cascade,
  request_id uuid not null,
  result jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, request_id)
);
revoke all on table private.health_requests from public, anon, authenticated, service_role;

-- Runs a quick add or a package save at most once per p_request_id.
create or replace function public.health_write_once(p_request_id uuid, p_kind text, p_args jsonb)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_user uuid := auth.uid();
  v_result jsonb;
begin
  if v_user is null then
    raise exception 'health write requires an authenticated user';
  end if;
  if p_request_id is null then
    raise exception 'request id required';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_user::text || p_request_id::text, 0));
  select result into v_result from private.health_requests
  where user_id = v_user and request_id = p_request_id;
  if v_result is not null then
    return v_result || '{"idempotent_replay": true}'::jsonb;
  end if;

  case p_kind
    when 'food' then
      v_result := public.health_quick_add_food((p_args->>'p_food_item_id')::uuid,
        coalesce((p_args->>'p_quantity')::numeric, 1), (p_args->>'p_eaten_at')::timestamptz, p_args->>'p_meal_type');
    when 'package' then
      v_result := public.health_quick_add_package((p_args->>'p_package_id')::uuid,
        (p_args->>'p_eaten_at')::timestamptz, p_args->>'p_meal_type');
    when 'save_package' then
      v_result := public.health_save_package(p_args->>'p_name', p_args->'p_items',
        (p_args->>'p_package_id')::uuid, p_args->>'p_meal_type', p_args->>'p_description',
        coalesce((p_args->>'p_is_favorite')::boolean, false), coalesce((p_args->>'p_create_foods')::boolean, false));
    else
      raise exception 'invalid kind';
  end case;

  delete from private.health_requests where user_id = v_user and created_at < now() - interval '1 day';
  insert into private.health_requests (user_id, request_id, result) values (v_user, p_request_id, v_result);
  return v_result;
end;
$$;
revoke all on function public.health_write_once(uuid, text, jsonb) from public, anon;
grant execute on function public.health_write_once(uuid, text, jsonb) to authenticated;

-- Replaces a food's conversions in one transaction, under the caller's RLS.
create or replace function public.health_replace_conversions(p_food_id uuid, p_conversions jsonb)
returns void
language plpgsql
security invoker
set search_path to ''
as $$
begin
  delete from public.food_item_conversions where food_item_id = p_food_id and user_id = auth.uid();
  insert into public.food_item_conversions (user_id, food_item_id, from_unit, to_unit, factor)
  select auth.uid(), p_food_id, c->>'from_unit', c->>'to_unit', (c->>'factor')::numeric
  from pg_catalog.jsonb_array_elements(p_conversions) c;
end;
$$;
revoke all on function public.health_replace_conversions(uuid, jsonb) from public, anon;
grant execute on function public.health_replace_conversions(uuid, jsonb) to authenticated;
