-- Local-only Phase 3 checks. Do not run against Production.
\set ON_ERROR_STOP on

do $$
declare
  v_user uuid := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  v_draft jsonb;
  v_item jsonb;
  v_commit jsonb;
  v_food uuid;
  v_pattern_before text;
  v_pattern_after text;
  v_count integer;
  v_reserve jsonb;
begin
  insert into auth.users (id, email)
  values (v_user, 'phase3-a@example.test')
  on conflict (id) do nothing;

  delete from public.meal_draft_items where user_id = v_user;
  delete from public.meal_drafts where user_id = v_user;
  delete from public.meal_log_items where user_id = v_user;
  update public.meal_pattern_stats set last_meal_log_id = null, saved_package_id = null where user_id = v_user;
  delete from public.meal_logs where user_id = v_user;
  delete from public.meal_package_items where user_id = v_user;
  delete from public.food_aliases where user_id = v_user;
  delete from public.meal_packages where user_id = v_user;
  delete from public.meal_pattern_stats where user_id = v_user;
  delete from public.food_item_conversions where user_id = v_user;
  delete from public.food_items where user_id = v_user;
  delete from public.health_ai_usage where user_id = v_user;
  delete from public.health_ai_calls where user_id = v_user;

  -- One egg from a base of two eggs.
  if private.health_scale_factor(1, 1, 'unit', 2, 'unit', null) <> 0.5 then
    raise exception 'one of two eggs should scale by 0.5';
  end if;
  -- 150 g from values per 100 g.
  if private.health_scale_factor(150, 1, 'gram', 100, 'gram', null) <> 1.5 then
    raise exception '150g from 100g should scale by 1.5';
  end if;
  -- Half serving.
  if private.health_scale_factor(0.5, 1, 'unit', 1, 'unit', null) <> 0.5 then
    raise exception 'half serving should scale by 0.5';
  end if;
  -- No conversion without a factor.
  if private.health_scale_factor(1, 1, 'unit', 100, 'gram', null) is not null then
    raise exception 'unit change without conversion must stay null';
  end if;

  v_draft := public.health_create_draft(
    v_user, 'חביתה', 'breakfast', 'user', now(), 'חביתה', null, 0.7,
    jsonb_build_array(jsonb_build_object(
      'name', 'חביתה',
      'quantity', 1,
      'serving_amount', 2,
      'serving_unit', 'unit',
      'nutrition_source', 'ai_estimate',
      'estimated', true,
      'assumptions', jsonb_build_array('מנת בסיס של שתי ביצים'),
      'estimated_weight_g', 120,
      'needs_review', false,
      'base_serving_amount', 2,
      'base_serving_unit', 'unit',
      'base_calories', 180,
      'base_protein_g', 12,
      'base_carbs_g', 1,
      'base_fat_g', 14,
      'base_fiber_g', 0,
      'candidates', '[]'::jsonb
    ))
  );
  v_item := v_draft->'items'->0;
  if (v_item->>'calories')::numeric <> 180 then
    raise exception 'base omelette should keep 180 calories, got %', v_item->>'calories';
  end if;
  if (v_item->>'estimated')::boolean is not true then
    raise exception 'ai item must stay estimated';
  end if;

  v_draft := public.health_update_draft(
    v_user, (v_draft->>'id')::uuid, null, null, null, null, null, null,
    jsonb_build_array(jsonb_build_object(
      'name', 'חביתה',
      'quantity', 0.5,
      'serving_amount', 2,
      'serving_unit', 'unit',
      'nutrition_source', 'ai_estimate',
      'estimated', true,
      'assumptions', jsonb_build_array('מנת בסיס של שתי ביצים'),
      'estimated_weight_g', 120,
      'base_serving_amount', 2,
      'base_serving_unit', 'unit',
      'base_calories', 180,
      'base_protein_g', 12,
      'base_carbs_g', 1,
      'base_fat_g', 14,
      'base_fiber_g', 0
    ))
  );
  if ((v_draft->'items'->0)->>'calories')::numeric <> 90 then
    raise exception 'half omelette should be 90 calories, got %', v_draft->'items'->0->>'calories';
  end if;

  -- Confirm without saving the food.
  v_commit := public.health_commit_draft(v_user, (v_draft->>'id')::uuid, '{}', '[]'::jsonb);
  if (v_commit->>'ok')::boolean is not true then
    raise exception 'confirm without library save failed: %', v_commit;
  end if;
  select count(*) into v_count from public.food_items where user_id = v_user and name = 'חביתה';
  if v_count <> 0 then
    raise exception 'confirm without save created a food';
  end if;
  select pattern_key into v_pattern_before from public.meal_logs where id = (v_commit->'meal_log'->>'id')::uuid;
  if v_pattern_before not like 'חביתה:%' then
    raise exception 'unsaved ai pattern should stay name-based: %', v_pattern_before;
  end if;
  if (select nutrition_source from public.meal_log_items where meal_log_id = (v_commit->'meal_log'->>'id')::uuid) <> 'ai_estimate' then
    raise exception 'meal snapshot lost nutrition source';
  end if;

  -- Save on a second draft, then reuse must keep the estimated mark and the same pattern family.
  v_draft := public.health_create_draft(
    v_user, 'חביתה', 'breakfast', 'user', now(), 'חביתה', null, 0.7,
    jsonb_build_array(jsonb_build_object(
      'name', 'חביתה',
      'quantity', 1,
      'serving_amount', 2,
      'serving_unit', 'unit',
      'nutrition_source', 'ai_estimate',
      'estimated', true,
      'assumptions', jsonb_build_array('מנת בסיס של שתי ביצים'),
      'estimated_weight_g', 120,
      'base_serving_amount', 2,
      'base_serving_unit', 'unit',
      'base_calories', 180,
      'base_protein_g', 12,
      'base_carbs_g', 1,
      'base_fat_g', 14,
      'base_fiber_g', 0
    ))
  );
  v_commit := public.health_commit_draft(
    v_user,
    (v_draft->>'id')::uuid,
    array[(v_draft->'items'->0->>'id')::uuid],
    '[]'::jsonb
  );
  if (v_commit->>'ok')::boolean is not true then
    raise exception 'save food commit failed: %', v_commit;
  end if;
  select id into v_food from public.food_items where user_id = v_user and name = 'חביתה' and archived = false;
  if v_food is null then
    raise exception 'saved food missing';
  end if;
  if (select source from public.food_items where id = v_food) <> 'ai_estimate' then
    raise exception 'saved ai food lost source';
  end if;
  if (select assumptions from public.food_items where id = v_food) <> array['מנת בסיס של שתי ביצים'] then
    raise exception 'saved ai food lost assumptions';
  end if;
  if (select estimated_weight_g from public.food_items where id = v_food) <> 120 then
    raise exception 'saved ai food lost estimated weight';
  end if;
  if (select is_verified from public.food_items where id = v_food) then
    raise exception 'saved ai food must stay unverified';
  end if;

  v_draft := public.health_create_draft(
    v_user, 'חביתה', 'breakfast', 'user', now(), 'חביתה', null, 1,
    jsonb_build_array(jsonb_build_object(
      'name', 'חביתה', 'food_item_id', v_food, 'quantity', 1, 'serving_amount', 2,
      'serving_unit', 'unit', 'match_stage', 'food_exact', 'candidates', '[]'::jsonb
    ))
  );
  if ((v_draft->'items'->0)->>'estimated')::boolean is not true then
    raise exception 'reused ai food must stay estimated';
  end if;
  if (v_draft->'items'->0->'assumptions') <> jsonb_build_array('מנת בסיס של שתי ביצים') then
    raise exception 'reused ai food lost assumptions: %', v_draft->'items'->0->'assumptions';
  end if;
  if ((v_draft->'items'->0)->>'estimated_weight_g')::numeric <> 120 then
    raise exception 'reused ai food lost estimated weight';
  end if;
  perform public.health_discard_draft(v_user, (v_draft->>'id')::uuid);

  update public.food_items set is_verified = true where id = v_food and user_id = v_user;
  v_draft := public.health_create_draft(
    v_user, 'חביתה', 'breakfast', 'user', now(), 'חביתה', null, 1,
    jsonb_build_array(jsonb_build_object(
      'name', 'חביתה', 'food_item_id', v_food, 'quantity', 1, 'serving_amount', 2,
      'serving_unit', 'unit', 'match_stage', 'food_exact', 'candidates', '[]'::jsonb
    ))
  );
  if ((v_draft->'items'->0)->>'estimated')::boolean is not false then
    raise exception 'verified ai food must drop the estimate mark';
  end if;
  v_commit := public.health_commit_draft(v_user, (v_draft->>'id')::uuid);
  select pattern_key into v_pattern_after from public.meal_logs where id = (v_commit->'meal_log'->>'id')::uuid;
  if split_part(v_pattern_after, ':', 1) <> 'חביתה' then
    raise exception 'saved ai food changed pattern identity: %', v_pattern_after;
  end if;

  -- Manual nutrient edit becomes the new base for later quantity changes.
  v_draft := public.health_create_draft(
    v_user, 'חביתה ידנית', 'snack', 'user', now(), 'חביתה', null, 0.7,
    jsonb_build_array(jsonb_build_object(
      'name', 'חביתה ידנית',
      'quantity', 1,
      'serving_amount', 2,
      'serving_unit', 'unit',
      'nutrition_source', 'ai_estimate',
      'base_serving_amount', 2,
      'base_serving_unit', 'unit',
      'base_calories', 180,
      'base_protein_g', 12,
      'base_carbs_g', 1,
      'base_fat_g', 14,
      'base_fiber_g', 0
    ))
  );
  v_draft := public.health_update_draft(
    v_user, (v_draft->>'id')::uuid, null, null, null, null, null, null,
    jsonb_build_array(jsonb_build_object(
      'name', 'חביתה ידנית',
      'quantity', 1,
      'serving_amount', 2,
      'serving_unit', 'unit',
      'manual_edit', true,
      'calories', 200,
      'protein_g', 12,
      'carbs_g', 1,
      'fat_g', 14,
      'fiber_g', 0,
      'nutrition_source', 'manual'
    ))
  );
  if ((v_draft->'items'->0)->>'calories')::numeric <> 200 then
    raise exception 'manual edit should keep 200 calories, got %', v_draft->'items'->0->>'calories';
  end if;
  v_draft := public.health_update_draft(
    v_user, (v_draft->>'id')::uuid, null, null, null, null, null, null,
    jsonb_build_array(jsonb_build_object(
      'name', 'חביתה ידנית',
      'quantity', 2,
      'serving_amount', 2,
      'serving_unit', 'unit',
      'nutrition_source', 'manual',
      'base_serving_amount', (v_draft->'items'->0->>'base_serving_amount')::numeric,
      'base_serving_unit', 'unit',
      'base_calories', 200,
      'base_protein_g', 12,
      'base_carbs_g', 1,
      'base_fat_g', 14,
      'base_fiber_g', 0
    ))
  );
  if ((v_draft->'items'->0)->>'calories')::numeric <> 400 then
    raise exception 'quantity after manual edit should scale edited calories, got %', v_draft->'items'->0->>'calories';
  end if;
  perform public.health_discard_draft(v_user, (v_draft->>'id')::uuid);

  -- Missing nutrients stay null and block commit.
  v_draft := public.health_create_draft(
    v_user, 'לא ידוע', 'snack', 'user', now(), 'לא ידוע', null, 0.2,
    jsonb_build_array(jsonb_build_object(
      'name', 'מזון לא ידוע',
      'quantity', 1,
      'serving_amount', 1,
      'serving_unit', 'unit',
      'nutrition_source', 'ai_estimate',
      'needs_review', true,
      'base_serving_amount', 1,
      'base_serving_unit', 'unit',
      'base_calories', null,
      'base_protein_g', null,
      'base_carbs_g', null,
      'base_fat_g', null,
      'base_fiber_g', null
    ))
  );
  if v_draft->'items'->0->>'calories' is not null then
    raise exception 'unknown calories must stay null';
  end if;
  if (v_draft->>'can_commit')::boolean is not false then
    raise exception 'missing nutrients must block commit';
  end if;
  perform public.health_discard_draft(v_user, (v_draft->>'id')::uuid);

  -- Rate limit reservation is serialized per user.
  delete from public.health_ai_usage where user_id = v_user;
  v_reserve := public.health_reserve_ai_call(v_user, 1, 10);
  if (v_reserve->>'allowed')::boolean is not true then
    raise exception 'first reservation should pass';
  end if;
  v_reserve := public.health_reserve_ai_call(v_user, 1, 10);
  if (v_reserve->>'allowed')::boolean is not false then
    raise exception 'second reservation should hit the daily limit';
  end if;

  raise notice 'health_phase3 sql checks passed';
end $$;
