-- Keep draft items in the order they were entered.
-- Do not apply to Production until a separate approval.
-- Does not rewrite the Phase 1 migrations already applied there.

alter table public.meal_draft_items
  add column if not exists sort_order integer not null default 0;

update public.meal_draft_items items
set sort_order = ordered.rn
from (
  select id, row_number() over (partition by meal_draft_id order by name, id) as rn
  from public.meal_draft_items
) ordered
where items.id = ordered.id
  and items.sort_order = 0;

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
  v_sort integer := 0;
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
    v_sort := v_sort + 1;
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
      quantity, serving_amount, serving_unit, confidence, sort_order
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
      nullif(v_item->>'confidence', '')::numeric,
      v_sort
    )
    returning id into v_item_id;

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
        order by items.sort_order, items.id
      )
      from public.meal_draft_items items
      where items.meal_draft_id = v_draft.id
        and items.user_id = p_user_id
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function private.health_replace_draft_items(uuid, uuid, jsonb) from public, anon, authenticated, service_role;
revoke all on function private.health_draft_payload(uuid, uuid) from public, anon, authenticated, service_role;
