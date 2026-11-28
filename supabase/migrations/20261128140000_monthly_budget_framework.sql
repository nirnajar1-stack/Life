-- Capture live Nir_DB budget-framework tables/columns in repo migrations.
-- Idempotent: tables already exist in production with Dec 2026–May 2027 seed data.

-- Enrich category budgets (scope / rollover / notes).
alter table public.monthly_budgets
  add column if not exists sub_category text,
  add column if not exists budget_scope text not null default 'category_total',
  add column if not exists budget_behavior text,
  add column if not exists rollover boolean not null default false,
  add column if not exists notes text;

do $$ begin
  alter table public.monthly_budgets
    add constraint monthly_budgets_budget_scope_check
    check (budget_scope = any (array['category_total', 'behavior_bucket', 'fund']));
exception when duplicate_object then null;
end $$;

-- Month-level income / savings / cap framework.
create table if not exists public.monthly_budget_summary (
  id uuid primary key default gen_random_uuid(),
  year integer not null,
  month integer not null check (month between 1 and 12),
  income_target numeric not null check (income_target >= 0),
  savings_target numeric not null check (savings_target >= 0),
  expense_cap numeric not null check (expense_cap >= 0),
  recurring_base numeric not null default 0 check (recurring_base >= 0),
  temporary_commitments numeric not null default 0 check (temporary_commitments >= 0),
  variable_budget numeric not null default 0 check (variable_budget >= 0),
  planned_buffer numeric not null default 0 check (planned_buffer >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (year, month)
);

create index if not exists monthly_budget_summary_year_month_idx
  on public.monthly_budget_summary (year, month);

-- Behavioral sub-budgets (e.g. food home / out / snacks). Detail only — do not
-- double-count into category totals or expense_cap.
create table if not exists public.monthly_budget_behavior_buckets (
  id uuid primary key default gen_random_uuid(),
  year integer not null,
  month integer not null check (month between 1 and 12),
  category text not null,
  bucket_key text not null,
  bucket_name text not null,
  budget_amount numeric not null check (budget_amount >= 0),
  rollover boolean not null default false,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (year, month, category, bucket_key)
);

create index if not exists monthly_budget_behavior_buckets_year_month_idx
  on public.monthly_budget_behavior_buckets (year, month);
