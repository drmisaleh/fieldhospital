-- Migration: 20260831200000_surgery_procedures_and_damage_control.sql
-- Description: Create dedicated surgery_procedures table for multi-procedure operations,
-- concurrent multi-user entries, anatomical region mapping, and Damage Control Surgery tracking.

do $$
begin
  -- 1. Create surgery_procedures table
  create table if not exists public.surgery_procedures (
    id uuid primary key default gen_random_uuid(),
    surgery_id uuid not null references public.actions (id) on delete cascade,
    patient_id uuid not null references public.patients (id) on delete cascade,
    encounter_id uuid not null references public.encounters (id) on delete cascade,

    -- Procedure & Anatomy details
    procedure_name text not null,
    anatomical_region text not null default 'abdomen',
    laterality text not null default 'na',
    specialty text,
    is_primary boolean not null default false,

    -- Surgical Team
    surgeon_id uuid references public.profiles (id) on delete set null,
    surgeon_name text,
    assistant_id uuid references public.profiles (id) on delete set null,
    assistant_name text,

    -- Perioperative Timing & Clinical Documentation
    start_time timestamptz,
    end_time timestamptz,
    findings text,
    procedure_description text,
    surgical_technique text,
    implants_or_hardware text,

    -- Audit & Metadata
    created_by text not null default 'System',
    created_by_id uuid references public.profiles (id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
  );

  -- 2. Indexes for efficient lookup and analytics
  create index if not exists idx_surgery_procedures_surgery_id on public.surgery_procedures (surgery_id);
  create index if not exists idx_surgery_procedures_patient_id on public.surgery_procedures (patient_id);
  create index if not exists idx_surgery_procedures_encounter_id on public.surgery_procedures (encounter_id);
  create index if not exists idx_surgery_procedures_region on public.surgery_procedures (anatomical_region);
  create index if not exists idx_surgery_procedures_surgeon on public.surgery_procedures (surgeon_id);

  -- 3. Row Level Security (RLS)
  alter table public.surgery_procedures enable row level security;

  if not exists (select 1 from pg_policies where tablename = 'surgery_procedures' and policyname = 'surgery_procedures_select') then
    create policy surgery_procedures_select on public.surgery_procedures
      for select using (auth.uid() is not null);
  end if;

  if not exists (select 1 from pg_policies where tablename = 'surgery_procedures' and policyname = 'surgery_procedures_insert') then
    create policy surgery_procedures_insert on public.surgery_procedures
      for insert with check (public.is_clinician() or public.is_nurse());
  end if;

  if not exists (select 1 from pg_policies where tablename = 'surgery_procedures' and policyname = 'surgery_procedures_update') then
    create policy surgery_procedures_update on public.surgery_procedures
      for update using (public.is_clinician() or public.is_nurse());
  end if;

  if not exists (select 1 from pg_policies where tablename = 'surgery_procedures' and policyname = 'surgery_procedures_delete') then
    create policy surgery_procedures_delete on public.surgery_procedures
      for delete using (public.is_admin() or public.is_clinician());
  end if;

  -- 4. Enable Supabase Realtime for live OR / multi-user updates
  begin
    alter publication supabase_realtime add table public.surgery_procedures;
  exception when others then
    null;
  end;

  -- 5. Backfill existing legacy surgery actions into surgery_procedures
  insert into public.surgery_procedures (
    surgery_id,
    patient_id,
    encounter_id,
    procedure_name,
    anatomical_region,
    laterality,
    specialty,
    is_primary,
    surgeon_name,
    findings,
    procedure_description,
    created_by,
    created_at,
    updated_at
  )
  select
    a.id,
    a.patient_id,
    a.encounter_id,
    coalesce(
      a.details->>'procedureName',
      case
        when a.title ilike 'Surgical Request:%' then trim(substring(a.title from 18))
        else a.title
      end
    ),
    'abdomen',
    'na',
    'General Surgery',
    true,
    coalesce(a.details->'operativeReport'->>'primarySurgeon', a.details->>'operatingSurgeon'),
    a.details->'operativeReport'->>'findings',
    a.details->'operativeReport'->>'procedureDescription',
    coalesce(a.details->'operativeReport'->>'completedBy', a.requested_by, 'System'),
    a.created_at,
    a.updated_at
  from public.actions a
  where a.category = 'surgery'
    and not exists (
      select 1 from public.surgery_procedures sp where sp.surgery_id = a.id
    );
end $$;
