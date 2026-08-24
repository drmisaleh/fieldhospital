-- Master Data Audit Trail and Lifecycle Management
-- Adds is_active status and history jsonb audit trail to wards, operation_theaters, and outpatient_clinics.

-- ---------------------------------------------------------------------------
-- wards
-- ---------------------------------------------------------------------------
alter table public.wards 
  add column if not exists is_active boolean not null default true,
  add column if not exists history jsonb not null default '[]'::jsonb;

create index if not exists wards_is_active_idx on public.wards (is_active);

-- ---------------------------------------------------------------------------
-- operation_theaters
-- ---------------------------------------------------------------------------
alter table public.operation_theaters 
  add column if not exists is_active boolean not null default true,
  add column if not exists history jsonb not null default '[]'::jsonb;

create index if not exists operation_theaters_is_active_idx on public.operation_theaters (is_active);

-- ---------------------------------------------------------------------------
-- outpatient_clinics
-- ---------------------------------------------------------------------------
alter table public.outpatient_clinics 
  add column if not exists history jsonb not null default '[]'::jsonb;

create index if not exists outpatient_clinics_is_active_idx on public.outpatient_clinics (is_active);

-- Note: tables are already members of supabase_realtime via 20260822200000_enable_realtime.sql

