-- Service-role entry points in public so Edge Functions do not need the private schema on the Data API.
-- Do not apply this file to Production until a separate approval.
-- private functions stay SECURITY DEFINER and lose EXECUTE for service_role.

create or replace function public.health_load_catalog(p_user_id uuid)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  select private.health_load_catalog(p_user_id);
$$;

create or replace function public.health_read_draft(p_user_id uuid, p_draft_id uuid)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  select private.health_read_draft(p_user_id, p_draft_id);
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
  p_items jsonb
) returns jsonb
language sql
security definer
set search_path = ''
as $$
  select private.health_create_draft(
    p_user_id, p_name, p_meal_type, p_meal_type_source, p_eaten_at,
    p_raw_text, p_matched_package_id, p_confidence, p_items
  );
$$;

create or replace function public.health_update_draft(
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
language sql
security definer
set search_path = ''
as $$
  select private.health_update_draft(
    p_user_id, p_draft_id, p_name, p_meal_type, p_meal_type_source,
    p_eaten_at, p_matched_package_id, p_confidence, p_items
  );
$$;

create or replace function public.health_discard_draft(p_user_id uuid, p_draft_id uuid)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  select private.health_discard_draft(p_user_id, p_draft_id);
$$;

create or replace function public.health_commit_draft(p_user_id uuid, p_draft_id uuid)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  select private.health_commit_draft(p_user_id, p_draft_id);
$$;

create or replace function public.health_mark_pattern_suggestion(p_user_id uuid, p_pattern_key text)
returns jsonb
language sql
security definer
set search_path = ''
as $$
  select private.health_mark_pattern_suggestion(p_user_id, p_pattern_key);
$$;

create or replace function public.health_link_saved_package(
  p_user_id uuid,
  p_pattern_key text,
  p_package_id uuid
) returns jsonb
language sql
security definer
set search_path = ''
as $$
  select private.health_link_saved_package(p_user_id, p_pattern_key, p_package_id);
$$;

revoke all on function public.health_load_catalog(uuid) from public, anon, authenticated;
revoke all on function public.health_read_draft(uuid, uuid) from public, anon, authenticated;
revoke all on function public.health_create_draft(uuid, text, text, text, timestamptz, text, uuid, numeric, jsonb) from public, anon, authenticated;
revoke all on function public.health_update_draft(uuid, uuid, text, text, text, timestamptz, uuid, numeric, jsonb) from public, anon, authenticated;
revoke all on function public.health_discard_draft(uuid, uuid) from public, anon, authenticated;
revoke all on function public.health_commit_draft(uuid, uuid) from public, anon, authenticated;
revoke all on function public.health_mark_pattern_suggestion(uuid, text) from public, anon, authenticated;
revoke all on function public.health_link_saved_package(uuid, text, uuid) from public, anon, authenticated;

grant execute on function public.health_load_catalog(uuid) to service_role;
grant execute on function public.health_read_draft(uuid, uuid) to service_role;
grant execute on function public.health_create_draft(uuid, text, text, text, timestamptz, text, uuid, numeric, jsonb) to service_role;
grant execute on function public.health_update_draft(uuid, uuid, text, text, text, timestamptz, uuid, numeric, jsonb) to service_role;
grant execute on function public.health_discard_draft(uuid, uuid) to service_role;
grant execute on function public.health_commit_draft(uuid, uuid) to service_role;
grant execute on function public.health_mark_pattern_suggestion(uuid, text) to service_role;
grant execute on function public.health_link_saved_package(uuid, text, uuid) to service_role;

revoke execute on function private.health_load_catalog(uuid) from service_role;
revoke execute on function private.health_read_draft(uuid, uuid) from service_role;
revoke execute on function private.health_create_draft(uuid, text, text, text, timestamptz, text, uuid, numeric, jsonb) from service_role;
revoke execute on function private.health_update_draft(uuid, uuid, text, text, text, timestamptz, uuid, numeric, jsonb) from service_role;
revoke execute on function private.health_discard_draft(uuid, uuid) from service_role;
revoke execute on function private.health_commit_draft(uuid, uuid) from service_role;
revoke execute on function private.health_mark_pattern_suggestion(uuid, text) from service_role;
revoke execute on function private.health_link_saved_package(uuid, text, uuid) from service_role;
revoke usage on schema private from service_role;
