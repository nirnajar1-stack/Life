-- Local-only Phase 4 checks. Do not run against Production.
\set ON_ERROR_STOP on

do $$
declare
  v_user uuid := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  v_other uuid := 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb';
  v_hash text;
  v_result jsonb;
  v_claim jsonb;
  v_replay jsonb;
  v_action uuid;
  v_draft jsonb;
  v_consumed jsonb;
begin
  insert into auth.users (id, email)
  values
    (v_user, 'phase4-a@example.test'),
    (v_other, 'phase4-b@example.test')
  on conflict (id) do nothing;

  delete from public.health_telegram_actions where user_id in (v_user, v_other);
  delete from public.health_telegram_updates where bot_id = '9001';
  delete from public.health_telegram_links where user_id in (v_user, v_other);
  delete from public.health_telegram_link_codes where user_id in (v_user, v_other);
  delete from public.health_telegram_link_attempts where bot_id = '9001';
  delete from public.meal_draft_items where user_id = v_user;
  delete from public.meal_drafts where user_id = v_user;

  v_hash := private.health_hash_link_code('TESTCODE');
  insert into public.health_telegram_link_codes (user_id, code_hash, expires_at)
  values (v_user, v_hash, timezone('utc', now()) + interval '10 minutes');

  v_result := public.health_consume_telegram_link('WRONGCOD', '111', '111', '9001');
  if v_result->>'ok' <> 'false' then
    raise exception 'wrong code must fail';
  end if;

  v_result := public.health_consume_telegram_link('TESTCODE', '111', '111', '9001');
  if v_result->>'ok' <> 'true' or v_result->>'user_id' <> v_user::text then
    raise exception 'valid code must link the owner';
  end if;

  v_result := public.health_consume_telegram_link('TESTCODE', '111', '111', '9001');
  if v_result->>'ok' <> 'false' then
    raise exception 'consumed code must not be reused';
  end if;

  insert into public.health_telegram_link_codes (user_id, code_hash, expires_at)
  values (v_other, private.health_hash_link_code('OTHERCOD'), timezone('utc', now()) + interval '10 minutes');
  v_result := public.health_consume_telegram_link('OTHERCOD', '111', '111', '9001');
  if v_result->>'error' <> 'already_linked' then
    raise exception 'one telegram account must not link to a second user';
  end if;

  v_claim := public.health_claim_telegram_update('9001', 15, '111', '77');
  if v_claim->>'state' <> 'claimed' then
    raise exception 'first update claim must succeed';
  end if;
  v_replay := public.health_claim_telegram_update('9001', 15, '111', '77');
  if v_replay->>'state' <> 'busy' then
    raise exception 'in-flight update must not be claimed twice';
  end if;
  perform public.health_finish_telegram_update('9001', 15, 'done', '{"text":"saved"}'::jsonb);
  v_replay := public.health_claim_telegram_update('9001', 15, '111', '77');
  if v_replay->>'state' <> 'replay' or v_replay->'reply'->>'text' <> 'saved' then
    raise exception 'finished update must replay the stored reply';
  end if;

  perform public.health_claim_telegram_update('9001', 16, '111', '78');
  perform public.health_finish_telegram_update('9001', 16, 'failed', null);
  v_claim := public.health_claim_telegram_update('9001', 16, '111', '78');
  if v_claim->>'state' <> 'claimed' then
    raise exception 'failed update must be claimable again';
  end if;

  v_draft := public.health_create_draft(
    v_user, 'בננה', 'snack', 'time_suggestion', timezone('utc', now()),
    'בננה', null, 1,
    '[{"name":"בננה","quantity":1,"serving_amount":1,"serving_unit":"unit"}]'::jsonb,
    'telegram_text', '9001', '111', '79'
  );
  if (v_draft->>'revision')::int <> 1 then
    raise exception 'new draft revision must start at 1';
  end if;

  v_action := public.health_create_telegram_action(
    v_user, '9001', '111', '111', (v_draft->>'id')::uuid, 1, 'confirm', '{}'::jsonb
  );
  v_draft := public.health_update_draft(
    v_user, (v_draft->>'id')::uuid, 'בננה', null, null, null, null, 1,
    '[{"name":"בננה","quantity":2,"serving_amount":1,"serving_unit":"unit"}]'::jsonb
  );
  if (v_draft->>'revision')::int <> 2 then
    raise exception 'draft update must bump revision';
  end if;

  v_consumed := public.health_consume_telegram_action(v_action, v_user, '9001', '111', '111');
  if v_consumed->>'error' <> 'stale_action' then
    raise exception 'old button must not confirm a changed draft';
  end if;

  v_action := public.health_create_telegram_action(
    v_user, '9001', '222', '111', (v_draft->>'id')::uuid, 2, 'confirm', '{}'::jsonb
  );
  v_consumed := public.health_consume_telegram_action(v_action, v_user, '9001', '111', '111');
  if v_consumed->>'error' <> 'invalid_action' then
    raise exception 'button from another sender must be rejected';
  end if;

  raise notice 'health phase 4 sql checks passed';
end;
$$;
