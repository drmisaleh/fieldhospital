-- Migration: 20260915200000_ward_assignment_and_isolation.sql
-- Description: Inpatient ward assignment on user profiles and view_all_wards permission.
--
--   - assigned_ward_ids on public.profiles: text[] of ward UUIDs a staff member
--     is assigned to. Defaults to '{}'.
--   - view_all_wards permission: distinguishes bedside nurses (restricted to
--     their assigned wards) from Team Leaders, Matrons, Doctors, and Admins who
--     have hospital-wide inpatient census and cross-ward access.

-- ---------------------------------------------------------------------------
-- 1. Profiles: assigned_ward_ids
-- ---------------------------------------------------------------------------
alter table public.profiles
  add column if not exists assigned_ward_ids text[] not null default '{}';

create index if not exists profiles_assigned_ward_ids_idx
  on public.profiles using gin (assigned_ward_ids);

comment on column public.profiles.assigned_ward_ids is
  'List of ward UUIDs this staff member is assigned to for inpatient duties.';

-- ---------------------------------------------------------------------------
-- 2. Permission: view_all_wards
-- ---------------------------------------------------------------------------
-- Grant view_all_wards to clinical supervisors, physicians and admins.
update public.roles
   set permissions = (
         select array_agg(distinct code order by code)
         from unnest(permissions || array['view_all_wards']) as code
       ),
       updated_at = now()
 where id in ('admin', 'doctor', 'surgeon', 'anesthetist');

-- ---------------------------------------------------------------------------
-- 3. Team Leader / Charge Nurse Role
-- ---------------------------------------------------------------------------
-- Seed or update a dedicated team_leader role if not already present.
insert into public.roles (id, name, description, is_system, permissions)
values (
  'team_leader',
  'Team Leader / Charge Nurse',
  'Senior nursing staff supervising multiple inpatient wards, patient allocations, and cross-ward care.',
  false,
  array[
    'access_inpatient_portal',
    'view_all_wards',
    'create_encounter',
    'edit_encounter',
    'close_encounter',
    'triage_patient',
    'record_vitals',
    'record_anthropometrics',
    'record_fluids',
    'nursing_care_plans',
    'administer_medication',
    'request_ward_stock'
  ]
)
on conflict (id) do update
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(public.roles.permissions || array['view_all_wards', 'access_inpatient_portal', 'request_ward_stock']) as code
),
updated_at = now();
