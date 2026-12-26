-- Keep Phase 1 confirmed drafts that have no committed meal id.
-- Do not apply to Production until a separate approval.
-- Safe to run after 20261219211000_health_phase2.sql.

alter table public.meal_drafts
  drop constraint if exists meal_drafts_commit_state_check;

alter table public.meal_drafts
  add constraint meal_drafts_commit_state_check
  check (
    committed_meal_log_id is null
    or status = 'confirmed'
  );
