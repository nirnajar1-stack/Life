-- Local-only Phase 2 checks. Do not run against Production.
\set ON_ERROR_STOP on

do $$
declare
  v_user_a uuid := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  v_user_b uuid := 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  v_food_a uuid := '11111111-1111-1111-1111-111111111111';
  v_food_b uuid := '22222222-2222-2222-2222-222222222222';
  v_draft jsonb;
  v_draft_id uuid;
  v_first jsonb;
  v_retry jsonb;
  v_cross jsonb;
  v_changed jsonb;
  v_link jsonb;
  v_pkg uuid;
  v_pkg_other uuid;
  v_pattern text;
  v_count integer;
  v_occ integer;
  v_suggested integer;
begin
  insert into auth.users (id, email)
  values
    (v_user_a, 'phase2-a@example.test'),
    (v_user_b, 'phase2-b@example.test')
  on conflict (id) do nothing;

  delete from public.meal_draft_items where user_id in (v_user_a, v_user_b);
  delete from public.meal_drafts where user_id in (v_user_a, v_user_b);
  delete from public.meal_log_items where user_id in (v_user_a, v_user_b);
  update public.meal_pattern_stats set last_meal_log_id = null, saved_package_id = null where user_id in (v_user_a, v_user_b);
  delete from public.meal_logs where user_id in (v_user_a, v_user_b);
  delete from public.meal_package_items where user_id in (v_user_a, v_user_b);
  delete from public.food_aliases where user_id in (v_user_a, v_user_b);
  delete from public.meal_packages where user_id in (v_user_a, v_user_b);
  delete from public.meal_pattern_stats where user_id in (v_user_a, v_user_b);
  delete from public.food_item_conversions where user_id in (v_user_a, v_user_b);
  delete from public.food_items where user_id in (v_user_a, v_user_b);
  delete from public.health_ai_usage where user_id in (v_user_a, v_user_b);
  delete from public.health_ai_calls where user_id in (v_user_a, v_user_b);

  insert into public.food_items (
    id, user_id, name, serving_amount, serving_unit, calories, protein_g, carbs_g, fat_g, fiber_g, source
  ) values
    (v_food_a, v_user_a, 'בננה', 1, 'unit', 105, 1.3, 27, 0.4, 3.1, 'manual'),
    (v_food_b, v_user_b, 'בננה', 1, 'unit', 105, 1.3, 27, 0.4, 3.1, 'manual')
  on conflict (id) do nothing;

  begin
    set local role authenticated;
    insert into public.meal_drafts (user_id, name, source, status)
    values (v_user_a, 'x', 'manual', 'open');
    raise exception 'authenticated insert should fail';
  exception
    when insufficient_privilege then
      null;
  end;
  reset role;

  begin
    set local role authenticated;
    perform public.health_load_catalog(v_user_a);
    raise exception 'authenticated execute should fail';
  exception
    when insufficient_privilege then
      null;
  end;
  reset role;

  set local role service_role;
  v_draft := public.health_create_draft(
    v_user_a, 'בננה', 'breakfast', 'time_suggestion', '2026-12-19T06:00:00Z', 'בננה', null, 1,
    jsonb_build_array(jsonb_build_object(
      'name', 'בננה', 'food_item_id', v_food_a, 'quantity', 1, 'serving_amount', 1,
      'serving_unit', 'unit', 'match_stage', 'alias', 'confidence', 0.95, 'candidates', '[]'::jsonb
    ))
  );
  v_draft_id := (v_draft->>'id')::uuid;

  insert into public.meal_drafts (user_id, name, meal_type, source, raw_text, status)
  values (v_user_a, 'טיוטה ישנה', 'breakfast', 'manual', 'בננה', 'confirmed');

  set local role service_role;
  v_draft := public.health_create_draft(
    v_user_a, 'סדר', 'lunch', 'time_suggestion', '2026-12-19T11:00:00Z', 'מעדן חלבון ובננה', null, 1,
    jsonb_build_array(
      jsonb_build_object(
        'name', 'מעדן חלבון', 'food_item_id', v_food_a, 'quantity', 1, 'serving_amount', 1,
        'serving_unit', 'unit', 'match_stage', 'alias', 'candidates', '[]'::jsonb
      ),
      jsonb_build_object(
        'name', 'בננה', 'food_item_id', v_food_a, 'quantity', 1, 'serving_amount', 1,
        'serving_unit', 'unit', 'match_stage', 'alias', 'candidates', '[]'::jsonb
      )
    )
  );
  if v_draft->'items'->0->>'name' <> 'מעדן חלבון' or v_draft->'items'->1->>'name' <> 'בננה' then
    raise exception 'draft items should keep intake order: %', v_draft->'items';
  end if;
  perform public.health_discard_draft(v_user_a, (v_draft->>'id')::uuid);

  if public.health_read_draft(v_user_b, v_draft_id) is not null then
    raise exception 'cross-user draft read leaked';
  end if;
  v_cross := public.health_commit_draft(v_user_b, v_draft_id);
  if v_cross->>'error' <> 'draft_not_found' then
    raise exception 'cross-user commit should be draft_not_found';
  end if;

  begin
    perform public.health_create_draft(
      v_user_a, 'זר', 'breakfast', 'user', now(), 'זר', null, 1,
      jsonb_build_array(jsonb_build_object(
        'name', 'זר', 'food_item_id', v_food_b, 'quantity', 1, 'serving_amount', 1,
        'serving_unit', 'unit', 'candidates', '[]'::jsonb
      ))
    );
    raise exception 'foreign food id should fail';
  exception
    when others then
      if sqlerrm not like '%food item not found%' then
        raise;
      end if;
  end;

  v_first := public.health_commit_draft(v_user_a, v_draft_id);
  v_pattern := v_first->'meal_log'->>'pattern_key';
  if (v_first->>'ok')::boolean is not true or (v_first->>'idempotent_replay')::boolean is not false then
    raise exception 'first commit failed: %', v_first;
  end if;
  if v_first->'package_suggestion'->>'prompt' <> 'save_as_package' then
    raise exception 'occurrence 1 should suggest package';
  end if;

  v_retry := public.health_commit_draft(v_user_a, v_draft_id);
  if (v_retry->>'idempotent_replay')::boolean is not true then
    raise exception 'retry should be idempotent';
  end if;
  if v_retry->'meal_log'->>'id' <> v_first->'meal_log'->>'id' then
    raise exception 'retry returned a different meal';
  end if;
  if v_retry->'package_suggestion'->>'prompt' <> 'save_as_package' then
    raise exception 'retry lost package suggestion';
  end if;

  reset role;
  select count(*) into v_count from public.meal_logs where user_id = v_user_a;
  if v_count <> 1 then
    raise exception 'retry created another meal';
  end if;
  select occurrence_count, last_suggested_count into v_occ, v_suggested
  from public.meal_pattern_stats where user_id = v_user_a;
  if v_occ <> 1 or v_suggested <> 1 then
    raise exception 'retry changed pattern counters';
  end if;

  -- draft_changed: mutate stored preview, commit must refuse.
  set local role service_role;
  v_draft := public.health_create_draft(
    v_user_a, 'בננה', 'breakfast', 'user', now(), 'בננה', null, 1,
    jsonb_build_array(jsonb_build_object(
      'name', 'בננה', 'food_item_id', v_food_a, 'quantity', 1, 'serving_amount', 1,
      'serving_unit', 'unit', 'match_stage', 'alias', 'candidates', '[]'::jsonb
    ))
  );
  v_draft_id := (v_draft->>'id')::uuid;
  reset role;
  update public.meal_draft_items set calories = calories + 10
  where meal_draft_id = v_draft_id and user_id = v_user_a;
  set local role service_role;
  v_changed := public.health_commit_draft(v_user_a, v_draft_id);
  if v_changed->>'error' <> 'draft_changed' then
    raise exception 'expected draft_changed, got %', v_changed;
  end if;
  reset role;
  select count(*) into v_count from public.meal_logs where user_id = v_user_a;
  if v_count <> 1 then
    raise exception 'draft_changed created a meal';
  end if;

  set local role service_role;
  perform public.health_mark_pattern_suggestion(v_user_a, v_pattern);
  reset role;

  -- occurrences 2 and 3: no suggestion. occurrence 4: suggest again after a dismiss.
  for v_count in 2..4 loop
    set local role service_role;
    v_draft := public.health_create_draft(
      v_user_a, 'בננה', 'breakfast', 'user', now(), 'בננה', null, 1,
      jsonb_build_array(jsonb_build_object(
        'name', 'בננה', 'food_item_id', v_food_a, 'quantity', 1, 'serving_amount', 1,
        'serving_unit', 'unit', 'match_stage', 'alias', 'candidates', '[]'::jsonb
      ))
    );
    v_first := public.health_commit_draft(v_user_a, (v_draft->>'id')::uuid);
    reset role;
    if v_count < 4 and v_first->'package_suggestion' <> 'null'::jsonb and v_first->'package_suggestion' is not null then
      raise exception 'occurrence % should not suggest', v_count;
    end if;
    if v_count = 4 and v_first->'package_suggestion'->>'prompt' <> 'save_as_package' then
      raise exception 'occurrence 4 should suggest again';
    end if;
  end loop;

  set local role service_role;
  v_draft := public.health_create_draft(
    v_user_a, 'בננה', 'breakfast', 'user', now(), 'בננה', null, 1,
    jsonb_build_array(jsonb_build_object(
      'name', 'בננה', 'food_item_id', v_food_a, 'quantity', 1, 'serving_amount', 1,
      'serving_unit', 'unit', 'match_stage', 'alias', 'candidates', '[]'::jsonb
    ))
  );
  v_first := public.health_commit_draft(v_user_a, (v_draft->>'id')::uuid);
  reset role;
  if v_first->'package_suggestion' is not null and v_first->'package_suggestion' <> 'null'::jsonb then
    raise exception 'occurrence 5 should not suggest: %', v_first->'package_suggestion';
  end if;

  insert into public.meal_packages (user_id, name, meal_type)
  values (v_user_a, 'בננה קבועה', 'breakfast')
  returning id into v_pkg;
  insert into public.meal_packages (user_id, name, meal_type)
  values (v_user_a, 'חבילה אחרת', 'snack')
  returning id into v_pkg_other;

  reset role;
  select pattern_key into v_pattern
  from public.meal_pattern_stats where user_id = v_user_a limit 1;
  set local role service_role;
  v_link := public.health_link_saved_package(v_user_a, v_pattern, v_pkg);
  if (v_link->>'ok')::boolean is not true then
    raise exception 'first link failed';
  end if;
  v_link := public.health_link_saved_package(v_user_a, v_pattern, v_pkg);
  if (v_link->>'ok')::boolean is not true then
    raise exception 'repeat link should succeed';
  end if;
  v_link := public.health_link_saved_package(v_user_a, v_pattern, v_pkg_other);
  if v_link->>'error' <> 'package_link_conflict' then
    raise exception 'different package should conflict';
  end if;

  -- After a saved package is linked, later commits of the same pattern do not suggest.
  set local role service_role;
  v_draft := public.health_create_draft(
    v_user_a, 'בננה', 'breakfast', 'user', now(), 'בננה', null, 1,
    jsonb_build_array(jsonb_build_object(
      'name', 'בננה', 'food_item_id', v_food_a, 'quantity', 1, 'serving_amount', 1,
      'serving_unit', 'unit', 'match_stage', 'alias', 'candidates', '[]'::jsonb
    ))
  );
  v_first := public.health_commit_draft(v_user_a, (v_draft->>'id')::uuid);
  if v_first->'package_suggestion' is not null and v_first->'package_suggestion' <> 'null'::jsonb then
    raise exception 'saved package should stop suggestions: %', v_first->'package_suggestion';
  end if;

  -- Occurrence 5 without a saved package would also stay silent; linking already covers the stop.
  v_draft := public.health_create_draft(
    v_user_a, 'בננה זמנית', 'snack', 'user', now(), 'בננה', null, 1,
    jsonb_build_array(jsonb_build_object(
      'name', 'בננה', 'food_item_id', v_food_a, 'quantity', 1, 'serving_amount', 2,
      'serving_unit', 'unit', 'match_stage', 'alias', 'candidates', '[]'::jsonb
    ))
  );
  v_draft_id := (v_draft->>'id')::uuid;
  perform public.health_discard_draft(v_user_a, v_draft_id);
  v_changed := public.health_commit_draft(v_user_a, v_draft_id);
  if v_changed->>'error' <> 'draft_not_open' then
    raise exception 'discarded draft should not commit: %', v_changed;
  end if;
  reset role;

  begin
    set local role authenticated;
    perform public.health_commit_draft(v_user_a, v_draft_id);
    raise exception 'authenticated public commit should fail';
  exception
    when insufficient_privilege then
      null;
  end;
  reset role;

  begin
    set local role service_role;
    perform private.health_commit_draft(v_user_a, v_draft_id, '{}', '[]'::jsonb);
    raise exception 'service_role private commit should fail';
  exception
    when insufficient_privilege then
      null;
  end;
  reset role;

  raise notice 'health_phase2 sql checks passed';
end $$;
