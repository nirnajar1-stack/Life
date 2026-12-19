-- Atomic create/edit for a meal package and its items.
-- Totals use the same conversion contract as meal commits:
-- to_amount = from_amount * factor.

create or replace function public.health_save_package(
  p_name text,
  p_items jsonb,
  p_package_id uuid default null,
  p_meal_type text default null,
  p_description text default null,
  p_is_favorite boolean default false
) returns jsonb
language plpgsql
security invoker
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
begin
  if v_user is null then
    raise exception 'health save package requires an authenticated user';
  end if;

  if p_name is null or pg_catalog.btrim(p_name) = '' then
    raise exception 'package name is required';
  end if;

  if p_meal_type is not null
     and p_meal_type not in ('breakfast', 'snack', 'lunch', 'dinner', 'other') then
    raise exception 'invalid meal_type';
  end if;

  if p_items is null
     or pg_catalog.jsonb_typeof(p_items) <> 'array'
     or pg_catalog.jsonb_array_length(p_items) = 0 then
    raise exception 'package requires at least one item';
  end if;

  if p_package_id is null then
    insert into public.meal_packages (
      user_id, name, meal_type, description, is_favorite
    ) values (
      v_user, pg_catalog.btrim(p_name), p_meal_type, p_description, coalesce(p_is_favorite, false)
    )
    returning * into v_package;
  else
    update public.meal_packages
    set name = pg_catalog.btrim(p_name),
        meal_type = p_meal_type,
        description = p_description,
        is_favorite = coalesce(p_is_favorite, false)
    where id = p_package_id
      and user_id = v_user
      and archived = false
    returning * into v_package;

    if v_package.id is null then
      raise exception 'package not found';
    end if;

    delete from public.meal_package_items
    where package_id = v_package.id
      and user_id = v_user;
  end if;

  for v_item in
    select value from pg_catalog.jsonb_array_elements(p_items)
  loop
    v_sort := v_sort + 1;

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
  where id = v_package.id
    and user_id = v_user
  returning * into v_package;

  return pg_catalog.jsonb_build_object(
    'package', pg_catalog.to_jsonb(v_package),
    'items', (
      select coalesce(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(items) order by items.sort_order), '[]'::jsonb)
      from public.meal_package_items items
      where items.package_id = v_package.id
        and items.user_id = v_user
    )
  );
end;
$$;

revoke all on function public.health_save_package(text, jsonb, uuid, text, text, boolean) from public, anon;
grant execute on function public.health_save_package(text, jsonb, uuid, text, text, boolean) to authenticated;
