-- Health Phase 4: dedicated Life Health Telegram bot.
-- Do not apply this file to Production until a separate approval.
-- Link codes, update dedup, and button binding stay on the server.
-- Authenticated users can only read their own link and call account RPCs.

alter table public.meal_drafts
  add column if not exists revision integer not null default 1,
  add column if not exists telegram_bot_id text;

create unique index if not exists meal_drafts_telegram_message_uidx
  on public.meal_drafts (telegram_bot_id, telegram_chat_id, telegram_message_id)
  where telegram_bot_id is not null
    and telegram_chat_id is not null
    and telegram_message_id is not null;

create table if not exists public.health_telegram_links (
  user_id uuid primary key references auth.users (id) on delete cascade,
  telegram_user_id text not null,
  telegram_chat_id text not null,
  bot_id text not null,
  enabled boolean not null default true,
  linked_at timestamptz not null default timezone('utc', now()),
  unique (bot_id, telegram_user_id),
  unique (bot_id, telegram_chat_id)
);

create table if not exists public.health_telegram_link_codes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  code_hash text not null unique,
  expires_at timestamptz not null,
  consumed_at timestamptz,
  created_at timestamptz not null default timezone('utc', now())
);

create index if not exists health_telegram_link_codes_user_idx
  on public.health_telegram_link_codes (user_id, created_at desc);

create table if not exists public.health_telegram_link_attempts (
  bot_id text not null,
  telegram_user_id text not null,
  attempt_count integer not null default 0,
  window_started_at timestamptz not null default timezone('utc', now()),
  locked_until timestamptz,
  primary key (bot_id, telegram_user_id)
);

create table if not exists public.health_telegram_updates (
  bot_id text not null,
  update_id bigint not null,
  chat_id text,
  message_id text,
  status text not null check (status in ('processing', 'done', 'failed')),
  reply jsonb,
  started_at timestamptz not null default timezone('utc', now()),
  finished_at timestamptz,
  primary key (bot_id, update_id)
);

create table if not exists public.health_telegram_actions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  bot_id text not null,
  telegram_user_id text not null,
  chat_id text not null,
  draft_id uuid not null,
  revision integer not null,
  action text not null check (action in ('confirm', 'discard', 'apply')),
  payload jsonb not null default '{}'::jsonb,
  expires_at timestamptz not null,
  consumed_at timestamptz,
  created_at timestamptz not null default timezone('utc', now()),
  foreign key (user_id, draft_id)
    references public.meal_drafts (user_id, id)
    on delete cascade
);

alter table public.health_telegram_links enable row level security;
alter table public.health_telegram_link_codes enable row level security;
alter table public.health_telegram_link_attempts enable row level security;
alter table public.health_telegram_updates enable row level security;
alter table public.health_telegram_actions enable row level security;

revoke all on table
  public.health_telegram_links,
  public.health_telegram_link_codes,
  public.health_telegram_link_attempts,
  public.health_telegram_updates,
  public.health_telegram_actions
from public, anon, authenticated;

grant select on table public.health_telegram_links to authenticated;
grant select, insert, update, delete on table
  public.health_telegram_links,
  public.health_telegram_link_codes,
  public.health_telegram_link_attempts,
  public.health_telegram_updates,
  public.health_telegram_actions
to service_role;

create policy health_telegram_links_select on public.health_telegram_links
  for select to authenticated
  using ((select auth.uid()) = user_id);

create or replace function private.health_hash_link_code(p_code text)
returns text
language sql
immutable
set search_path = ''
as $$
  select pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(pg_catalog.upper(pg_catalog.btrim(p_code)), 'UTF8')), 'hex');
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
$$;

drop function if exists public.health_create_draft(uuid, text, text, text, timestamptz, text, uuid, numeric, jsonb);
drop function if exists private.health_create_draft(uuid, text, text, text, timestamptz, text, uuid, numeric, jsonb);

create or replace function private.health_create_draft(
  p_user_id uuid,
  p_name text,
  p_meal_type text,
  p_meal_type_source text,
  p_eaten_at timestamptz,
  p_raw_text text,
  p_matched_package_id uuid,
  p_confidence numeric,
  p_items jsonb,
  p_source text default 'manual',
  p_telegram_bot_id text default null,
  p_telegram_chat_id text default null,
  p_telegram_message_id text default null
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_draft_id uuid;
  v_source text := coalesce(nullif(pg_catalog.btrim(p_source), ''), 'manual');
begin
  perform private.health_require_user(p_user_id);

  if p_name is null or pg_catalog.btrim(p_name) = '' then
    raise exception 'draft name is required';
  end if;
  if v_source not in ('manual', 'package', 'quick_add', 'telegram_text', 'telegram_image', 'agent') then
    raise exception 'invalid source';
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
    confidence, matched_package_id, status, requires_confirmation,
    telegram_bot_id, telegram_chat_id, telegram_message_id, revision
  ) values (
    p_user_id,
    pg_catalog.btrim(p_name),
    p_meal_type,
    p_meal_type_source,
    coalesce(p_eaten_at, timezone('utc', now())),
    v_source,
    p_raw_text,
    p_confidence,
    p_matched_package_id,
    'open',
    true,
    p_telegram_bot_id,
    p_telegram_chat_id,
    p_telegram_message_id,
    1
  )
  returning id into v_draft_id;

  perform private.health_replace_draft_items(p_user_id, v_draft_id, p_items);
  return private.health_draft_payload(p_user_id, v_draft_id);
end;
$$;

create or replace function public.health_create_draft(
  p_user_id uuid,
  p_name text,
  p_meal_type text,
  p_meal_type_source text,
  p_eaten_at timestamptz,
  p_raw_text text,
  p_matched_package_id uuid,
  p_confidence numeric,
  p_items jsonb,
  p_source text default 'manual',
  p_telegram_bot_id text default null,
  p_telegram_chat_id text default null,
  p_telegram_message_id text default null
) returns jsonb
language sql
security definer
set search_path = ''
as $$
  select private.health_create_draft(
    p_user_id, p_name, p_meal_type, p_meal_type_source, p_eaten_at,
    p_raw_text, p_matched_package_id, p_confidence, p_items,
    p_source, p_telegram_bot_id, p_telegram_chat_id, p_telegram_message_id
  );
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
      requires_confirmation = true,
      revision = revision + 1
  where id = p_draft_id
    and user_id = p_user_id
    and status = 'open';

  if p_items is not null then
    perform private.health_replace_draft_items(p_user_id, p_draft_id, p_items);
  end if;

  return private.health_draft_payload(p_user_id, p_draft_id);
end;
$$;

create or replace function public.health_telegram_status()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_link public.health_telegram_links%rowtype;
begin
  if v_user is null then
    raise exception 'telegram status requires an authenticated user';
  end if;
  select * into v_link from public.health_telegram_links where user_id = v_user;
  if v_link.user_id is null then
    return pg_catalog.jsonb_build_object('linked', false, 'enabled', false);
  end if;
  return pg_catalog.jsonb_build_object(
    'linked', true,
    'enabled', v_link.enabled,
    'linked_at', v_link.linked_at
  );
end;
$$;

create or replace function public.health_create_telegram_link_code()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
  v_alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_code text := '';
  v_i integer;
  v_expires timestamptz := timezone('utc', now()) + interval '10 minutes';
begin
  if v_user is null then
    raise exception 'telegram link code requires an authenticated user';
  end if;

  update public.health_telegram_link_codes
  set consumed_at = timezone('utc', now())
  where user_id = v_user and consumed_at is null;

  for v_i in 1..8 loop
    v_code := v_code || pg_catalog.substr(
      v_alphabet,
      1 + (pg_catalog.get_byte(pg_catalog.decode(pg_catalog.md5(pg_catalog.random()::text || pg_catalog.clock_timestamp()::text), 'hex'), 0) % pg_catalog.length(v_alphabet)),
      1
    );
  end loop;

  insert into public.health_telegram_link_codes (user_id, code_hash, expires_at)
  values (v_user, private.health_hash_link_code(v_code), v_expires);

  return pg_catalog.jsonb_build_object(
    'code', v_code,
    'expires_at', v_expires
  );
end;
$$;

create or replace function public.health_set_telegram_enabled(p_enabled boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then
    raise exception 'telegram enable requires an authenticated user';
  end if;
  update public.health_telegram_links
  set enabled = coalesce(p_enabled, false)
  where user_id = v_user;
  if not found then
    return pg_catalog.jsonb_build_object('linked', false, 'enabled', false);
  end if;
  return public.health_telegram_status();
end;
$$;

create or replace function public.health_unlink_telegram()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then
    raise exception 'telegram unlink requires an authenticated user';
  end if;
  delete from public.health_telegram_links where user_id = v_user;
  update public.health_telegram_link_codes
  set consumed_at = timezone('utc', now())
  where user_id = v_user and consumed_at is null;
  return pg_catalog.jsonb_build_object('linked', false, 'enabled', false);
end;
$$;

create or replace function public.health_consume_telegram_link(
  p_code text,
  p_telegram_user_id text,
  p_chat_id text,
  p_bot_id text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_attempt public.health_telegram_link_attempts%rowtype;
  v_code public.health_telegram_link_codes%rowtype;
  v_existing public.health_telegram_links%rowtype;
begin
  if p_telegram_user_id is null or p_chat_id is null or p_bot_id is null then
    return pg_catalog.jsonb_build_object('ok', false, 'error', 'invalid_link');
  end if;

  insert into public.health_telegram_link_attempts (bot_id, telegram_user_id)
  values (p_bot_id, p_telegram_user_id)
  on conflict (bot_id, telegram_user_id) do nothing;

  select * into v_attempt
  from public.health_telegram_link_attempts
  where bot_id = p_bot_id and telegram_user_id = p_telegram_user_id
  for update;

  if v_attempt.locked_until is not null and v_attempt.locked_until > timezone('utc', now()) then
    return pg_catalog.jsonb_build_object('ok', false, 'error', 'link_locked');
  end if;

  if v_attempt.window_started_at < timezone('utc', now()) - interval '15 minutes' then
    update public.health_telegram_link_attempts
    set attempt_count = 0, window_started_at = timezone('utc', now()), locked_until = null
    where bot_id = p_bot_id and telegram_user_id = p_telegram_user_id;
    v_attempt.attempt_count := 0;
  end if;

  select * into v_code
  from public.health_telegram_link_codes
  where code_hash = private.health_hash_link_code(coalesce(p_code, ''))
  for update;

  if v_code.id is null
     or v_code.consumed_at is not null
     or v_code.expires_at <= timezone('utc', now()) then
    update public.health_telegram_link_attempts
    set attempt_count = attempt_count + 1,
        locked_until = case
          when attempt_count + 1 >= 5 then timezone('utc', now()) + interval '15 minutes'
          else locked_until
        end
    where bot_id = p_bot_id and telegram_user_id = p_telegram_user_id;
    return pg_catalog.jsonb_build_object('ok', false, 'error', 'invalid_link');
  end if;

  select * into v_existing
  from public.health_telegram_links
  where bot_id = p_bot_id
    and (telegram_user_id = p_telegram_user_id or telegram_chat_id = p_chat_id or user_id = v_code.user_id)
  for update;

  if v_existing.user_id is not null and (
    v_existing.user_id <> v_code.user_id
    or v_existing.telegram_user_id <> p_telegram_user_id
    or v_existing.telegram_chat_id <> p_chat_id
  ) then
    return pg_catalog.jsonb_build_object('ok', false, 'error', 'already_linked');
  end if;

  update public.health_telegram_link_codes
  set consumed_at = timezone('utc', now())
  where id = v_code.id and consumed_at is null;

  if not found then
    return pg_catalog.jsonb_build_object('ok', false, 'error', 'invalid_link');
  end if;

  insert into public.health_telegram_links (
    user_id, telegram_user_id, telegram_chat_id, bot_id, enabled, linked_at
  ) values (
    v_code.user_id, p_telegram_user_id, p_chat_id, p_bot_id, true, timezone('utc', now())
  )
  on conflict (user_id) do update
    set telegram_user_id = excluded.telegram_user_id,
        telegram_chat_id = excluded.telegram_chat_id,
        bot_id = excluded.bot_id,
        enabled = true,
        linked_at = excluded.linked_at;

  update public.health_telegram_link_attempts
  set attempt_count = 0, locked_until = null, window_started_at = timezone('utc', now())
  where bot_id = p_bot_id and telegram_user_id = p_telegram_user_id;

  return pg_catalog.jsonb_build_object('ok', true, 'user_id', v_code.user_id);
end;
$$;

create or replace function public.health_lookup_telegram_link(
  p_telegram_user_id text,
  p_chat_id text,
  p_bot_id text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_link public.health_telegram_links%rowtype;
begin
  select * into v_link
  from public.health_telegram_links
  where bot_id = p_bot_id
    and telegram_user_id = p_telegram_user_id
    and telegram_chat_id = p_chat_id;
  if v_link.user_id is null then
    return null;
  end if;
  return pg_catalog.jsonb_build_object(
    'user_id', v_link.user_id,
    'enabled', v_link.enabled
  );
end;
$$;

create or replace function public.health_claim_telegram_update(
  p_bot_id text,
  p_update_id bigint,
  p_chat_id text,
  p_message_id text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row public.health_telegram_updates%rowtype;
begin
  insert into public.health_telegram_updates (bot_id, update_id, chat_id, message_id, status)
  values (p_bot_id, p_update_id, p_chat_id, p_message_id, 'processing')
  on conflict (bot_id, update_id) do nothing;

  if found then
    return pg_catalog.jsonb_build_object('state', 'claimed');
  end if;

  select * into v_row
  from public.health_telegram_updates
  where bot_id = p_bot_id and update_id = p_update_id
  for update;

  if v_row.status = 'done' then
    return pg_catalog.jsonb_build_object('state', 'replay', 'reply', v_row.reply);
  end if;

  if v_row.status = 'processing'
     and v_row.started_at > timezone('utc', now()) - interval '2 minutes' then
    return pg_catalog.jsonb_build_object('state', 'busy');
  end if;

  update public.health_telegram_updates
  set status = 'processing',
      chat_id = p_chat_id,
      message_id = p_message_id,
      reply = null,
      started_at = timezone('utc', now()),
      finished_at = null
  where bot_id = p_bot_id and update_id = p_update_id;

  return pg_catalog.jsonb_build_object('state', 'claimed');
end;
$$;

create or replace function public.health_finish_telegram_update(
  p_bot_id text,
  p_update_id bigint,
  p_status text,
  p_reply jsonb
) returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_status not in ('done', 'failed') then
    raise exception 'invalid telegram update status';
  end if;
  update public.health_telegram_updates
  set status = p_status,
      reply = case when p_status = 'done' then p_reply else null end,
      finished_at = timezone('utc', now())
  where bot_id = p_bot_id and update_id = p_update_id;
end;
$$;

create or replace function public.health_create_telegram_action(
  p_user_id uuid,
  p_bot_id text,
  p_telegram_user_id text,
  p_chat_id text,
  p_draft_id uuid,
  p_revision integer,
  p_action text,
  p_payload jsonb default '{}'::jsonb
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  perform private.health_require_user(p_user_id);
  insert into public.health_telegram_actions (
    user_id, bot_id, telegram_user_id, chat_id, draft_id, revision, action, payload, expires_at
  ) values (
    p_user_id, p_bot_id, p_telegram_user_id, p_chat_id, p_draft_id, p_revision, p_action,
    coalesce(p_payload, '{}'::jsonb), timezone('utc', now()) + interval '24 hours'
  )
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.health_consume_telegram_action(
  p_action_id uuid,
  p_user_id uuid,
  p_bot_id text,
  p_telegram_user_id text,
  p_chat_id text
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_action public.health_telegram_actions%rowtype;
  v_draft public.meal_drafts%rowtype;
begin
  select * into v_action
  from public.health_telegram_actions
  where id = p_action_id
  for update;

  if v_action.id is null
     or v_action.user_id <> p_user_id
     or v_action.bot_id <> p_bot_id
     or v_action.telegram_user_id <> p_telegram_user_id
     or v_action.chat_id <> p_chat_id
     or v_action.expires_at <= timezone('utc', now()) then
    return pg_catalog.jsonb_build_object('ok', false, 'error', 'invalid_action');
  end if;

  if v_action.consumed_at is not null then
    return pg_catalog.jsonb_build_object('ok', false, 'error', 'action_used');
  end if;

  select * into v_draft
  from public.meal_drafts
  where id = v_action.draft_id and user_id = p_user_id
  for update;

  if v_draft.id is null then
    return pg_catalog.jsonb_build_object('ok', false, 'error', 'invalid_action');
  end if;

  if v_draft.revision <> v_action.revision or v_draft.status <> 'open' then
    return pg_catalog.jsonb_build_object(
      'ok', false,
      'error', 'stale_action',
      'draft_id', v_draft.id,
      'revision', v_draft.revision,
      'status', v_draft.status
    );
  end if;

  update public.health_telegram_actions
  set consumed_at = timezone('utc', now())
  where id = v_action.id and consumed_at is null;

  return pg_catalog.jsonb_build_object(
    'ok', true,
    'action', v_action.action,
    'draft_id', v_action.draft_id,
    'revision', v_action.revision,
    'payload', v_action.payload
  );
end;
$$;

create or replace function public.health_commit_telegram_draft(
  p_user_id uuid,
  p_draft_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_result jsonb;
  v_meal_id uuid;
begin
  v_result := private.health_commit_draft(p_user_id, p_draft_id, '{}'::uuid[], '[]'::jsonb);
  if coalesce((v_result->>'ok')::boolean, false) then
    v_meal_id := nullif(v_result->'meal_log'->>'id', '')::uuid;
    update public.meal_logs
    set source = 'telegram_text'
    where id = v_meal_id
      and user_id = p_user_id
      and source = 'manual'
      and exists (
        select 1 from public.meal_drafts
        where id = p_draft_id and user_id = p_user_id and source = 'telegram_text'
      );
    if v_meal_id is not null then
      v_result := pg_catalog.jsonb_set(
        v_result,
        '{meal_log,source}',
        '"telegram_text"'::jsonb,
        true
      );
    end if;
  end if;
  return v_result;
end;
$$;

revoke all on function private.health_hash_link_code(text) from public, anon, authenticated, service_role;
revoke all on function public.health_telegram_status() from public, anon;
revoke all on function public.health_create_telegram_link_code() from public, anon;
revoke all on function public.health_set_telegram_enabled(boolean) from public, anon;
revoke all on function public.health_unlink_telegram() from public, anon;
grant execute on function public.health_telegram_status() to authenticated;
grant execute on function public.health_create_telegram_link_code() to authenticated;
grant execute on function public.health_set_telegram_enabled(boolean) to authenticated;
grant execute on function public.health_unlink_telegram() to authenticated;

revoke all on function public.health_create_draft(uuid, text, text, text, timestamptz, text, uuid, numeric, jsonb, text, text, text, text) from public, anon, authenticated;
grant execute on function public.health_create_draft(uuid, text, text, text, timestamptz, text, uuid, numeric, jsonb, text, text, text, text) to service_role;
revoke all on function private.health_create_draft(uuid, text, text, text, timestamptz, text, uuid, numeric, jsonb, text, text, text, text) from public, anon, authenticated, service_role;

revoke all on function public.health_consume_telegram_link(text, text, text, text) from public, anon, authenticated;
revoke all on function public.health_lookup_telegram_link(text, text, text) from public, anon, authenticated;
revoke all on function public.health_claim_telegram_update(text, bigint, text, text) from public, anon, authenticated;
revoke all on function public.health_finish_telegram_update(text, bigint, text, jsonb) from public, anon, authenticated;
revoke all on function public.health_create_telegram_action(uuid, text, text, text, uuid, integer, text, jsonb) from public, anon, authenticated;
revoke all on function public.health_consume_telegram_action(uuid, uuid, text, text, text) from public, anon, authenticated;
revoke all on function public.health_commit_telegram_draft(uuid, uuid) from public, anon, authenticated;
grant execute on function public.health_consume_telegram_link(text, text, text, text) to service_role;
grant execute on function public.health_lookup_telegram_link(text, text, text) to service_role;
grant execute on function public.health_claim_telegram_update(text, bigint, text, text) to service_role;
grant execute on function public.health_finish_telegram_update(text, bigint, text, jsonb) to service_role;
grant execute on function public.health_create_telegram_action(uuid, text, text, text, uuid, integer, text, jsonb) to service_role;
grant execute on function public.health_consume_telegram_action(uuid, uuid, text, text, text) to service_role;
grant execute on function public.health_commit_telegram_draft(uuid, uuid) to service_role;

notify pgrst, 'reload schema';
