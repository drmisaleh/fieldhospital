-- Migration: 20260908090000_duty_roster.sql
-- Description: Generic Duty Roster / Shift Assignment system.
--
--   Shift -> Department -> Duty Role -> Staff
--
-- Deliberately generic: departments, duty roles and the roles a department
-- normally staffs are all rows, never columns. Adding an ICU, renaming a role
-- or changing a department's staffing pattern is data entry, not a migration.
--
-- Two naming decisions worth recording, because both look like duplication
-- until you know what already exists in this schema:
--
--   * `departments` is new. There was no department entity: wards,
--     operation_theaters and outpatient_clinics are three separate master-data
--     tables, and ER/OPD exist only as portal permissions. Rather than migrate
--     three tables that patients, encounters and actions already reference,
--     `departments` carries an optional soft link (unit_type/unit_id) back to
--     the facility unit it represents, and is seeded from those tables below.
--
--   * `duty_roles` is NOT `public.roles`. public.roles is the RBAC table -
--     'doctor', 'nurse', with permission arrays driving has_permission().
--     A duty role ('Scrub Nurse', 'Team Leader') is a position on a shift, not
--     a set of capabilities: one nurse account fills Scrub Nurse today and
--     Circulating Nurse tomorrow with identical permissions throughout.
--     duty_roles.eligible_role_ids references public.roles(id) so that
--     eligibility filtering reuses the existing staff structure instead of
--     duplicating it.

-- ---------------------------------------------------------------------------
-- 0. Permissions. Reading the roster is open to any authenticated user - staff
--    must be able to see who is on duty. Writing and publishing are separate:
--    a ward clerk may draft a roster that only a matron publishes.
-- ---------------------------------------------------------------------------
update public.roles
   set permissions = array(
         select distinct unnest(
           permissions || array['manage_roster', 'publish_roster', 'configure_roster']
         )
       )
 where id = 'admin';

-- ---------------------------------------------------------------------------
-- 1. departments
-- ---------------------------------------------------------------------------
create table if not exists public.departments (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  code        text not null,
  kind        text not null default 'other'
              check (kind in ('operating_theater', 'ward', 'emergency', 'outpatient',
                              'icu', 'recovery', 'laboratory', 'radiology',
                              'pharmacy', 'other')),

  -- Soft link to the facility unit this department stands for, when one exists.
  -- Not a foreign key: it targets three different tables. Kept nullable because
  -- a department such as 'Emergency Department' has no row in any of them.
  unit_type   text check (unit_type in ('ward', 'operation_theater', 'outpatient_clinic')),
  unit_id     uuid,

  sort_order  int not null default 0,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  history     jsonb not null default '[]'::jsonb,

  constraint departments_unit_pair check (
    (unit_type is null and unit_id is null) or
    (unit_type is not null and unit_id is not null)
  )
);

create unique index if not exists departments_code_key on public.departments (lower(code));
create index if not exists departments_active_idx on public.departments (is_active, sort_order);

comment on table public.departments is
  'Staffable units for the duty roster. Optionally linked to a ward, OT or clinic.';

-- ---------------------------------------------------------------------------
-- 2. shift_types - configurable, because "three shifts" is an assumption.
-- ---------------------------------------------------------------------------
create table if not exists public.shift_types (
  id            text primary key,
  name          text not null,
  default_start time,
  default_end   time,
  is_custom     boolean not null default false,
  sort_order    int not null default 0,
  is_active     boolean not null default true,
  created_at    timestamptz not null default now()
);

insert into public.shift_types (id, name, default_start, default_end, is_custom, sort_order) values
  ('morning',  'Morning',  '08:00', '16:00', false, 1),
  ('evening',  'Evening',  '16:00', '00:00', false, 2),
  ('night',    'Night',    '00:00', '08:00', false, 3),
  ('full_day', '24 Hours', '08:00', '08:00', false, 4),
  ('custom',   'Custom',   null,    null,    true,  5)
on conflict (id) do nothing;

-- ---------------------------------------------------------------------------
-- 3. duty_roles - positions on a shift. See header note on public.roles.
-- ---------------------------------------------------------------------------
create table if not exists public.duty_roles (
  id                uuid primary key default gen_random_uuid(),
  name              text not null,
  description       text,

  -- RBAC role ids whose holders may fill this position. Empty = anyone.
  -- Not an FK array (Postgres has none); validated in the app and by
  -- roster_eligible_staff() below.
  eligible_role_ids text[] not null default '{}',

  is_active         boolean not null default true,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  history           jsonb not null default '[]'::jsonb
);

create unique index if not exists duty_roles_name_key on public.duty_roles (lower(name));
create index if not exists duty_roles_active_idx on public.duty_roles (is_active);

comment on table public.duty_roles is
  'Duty positions (Scrub Nurse, Team Leader). Distinct from public.roles (RBAC).';

-- ---------------------------------------------------------------------------
-- 4. department_roles - the TEMPLATE. What a department normally staffs.
--    Editing a shift never touches these rows; see requirement 6.
-- ---------------------------------------------------------------------------
create table if not exists public.department_roles (
  id             uuid primary key default gen_random_uuid(),
  department_id  uuid not null references public.departments (id) on delete cascade,
  duty_role_id   uuid not null references public.duty_roles (id) on delete cascade,
  is_required    boolean not null default true,
  allow_multiple boolean not null default false,
  min_staff      int not null default 1 check (min_staff >= 0),
  sort_order     int not null default 0,
  created_at     timestamptz not null default now(),
  unique (department_id, duty_role_id)
);

create index if not exists department_roles_dept_idx
  on public.department_roles (department_id, sort_order);

-- ---------------------------------------------------------------------------
-- 5. shifts
-- ---------------------------------------------------------------------------
create table if not exists public.shifts (
  id            uuid primary key default gen_random_uuid(),
  shift_date    date not null,
  starts_at     timestamptz not null,
  ends_at       timestamptz not null,
  shift_type_id text not null references public.shift_types (id),
  status        text not null default 'draft'
                check (status in ('draft', 'published', 'active', 'completed', 'cancelled')),
  notes         text,
  created_by    uuid references public.profiles (id) on delete set null,
  published_by  uuid references public.profiles (id) on delete set null,
  published_at  timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),

  constraint shifts_window_ordered check (ends_at > starts_at)
);

create index if not exists shifts_date_idx on public.shifts (shift_date desc);
create index if not exists shifts_window_idx on public.shifts (starts_at, ends_at);
create index if not exists shifts_status_idx on public.shifts (status);

comment on column public.shifts.ends_at is
  'Absolute end. A night shift crosses midnight, so this is stored rather than '
  'derived - every "who is on duty now" query is then a plain range test.';

-- ---------------------------------------------------------------------------
-- 6. shift_departments
-- ---------------------------------------------------------------------------
create table if not exists public.shift_departments (
  id            uuid primary key default gen_random_uuid(),
  shift_id      uuid not null references public.shifts (id) on delete cascade,
  department_id uuid not null references public.departments (id) on delete restrict,
  notes         text,
  sort_order    int not null default 0,
  created_at    timestamptz not null default now(),
  unique (shift_id, department_id)   -- requirement 10: no duplicate departments
);

create index if not exists shift_departments_shift_idx on public.shift_departments (shift_id);

-- ---------------------------------------------------------------------------
-- 7. shift_assignments
-- ---------------------------------------------------------------------------
create table if not exists public.shift_assignments (
  id                  uuid primary key default gen_random_uuid(),
  shift_department_id uuid not null references public.shift_departments (id) on delete cascade,

  -- Denormalised from shift_departments, maintained by the trigger below.
  -- Supabase realtime streams filter one column on the base table and cannot
  -- join, so without this the roster screen would have to subscribe to every
  -- assignment in the hospital and filter client-side.
  shift_id            uuid references public.shifts (id) on delete cascade,

  duty_role_id        uuid not null references public.duty_roles (id) on delete restrict,
  staff_id            uuid references public.profiles (id) on delete restrict,

  -- Snapshot of the staff member's RBAC role when assigned. Roles are mutable
  -- rows; a roster from last month must still read correctly afterwards.
  staff_role_snapshot text,

  -- Set when a supervisor knowingly accepted a detected conflict, with why.
  conflict_override   boolean not null default false,
  override_reason     text,

  -- Write-only inbox for the audit trigger. The client sets it in the same
  -- UPDATE that changes staff_id; the trigger copies it into
  -- shift_assignment_history and blanks it, so it never accumulates state.
  change_reason       text,

  sort_order          int not null default 0,
  created_by          uuid references public.profiles (id) on delete set null,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);

-- A vacant slot (staff_id null) is legal and is what an unfilled required role
-- looks like. The partial index lets many vacancies coexist while still
-- refusing the same person twice in one role.
create unique index if not exists shift_assignments_no_duplicate_person
  on public.shift_assignments (shift_department_id, duty_role_id, staff_id)
  where staff_id is not null;

create index if not exists shift_assignments_dept_idx
  on public.shift_assignments (shift_department_id, sort_order);
create index if not exists shift_assignments_staff_idx
  on public.shift_assignments (staff_id);
create index if not exists shift_assignments_shift_idx
  on public.shift_assignments (shift_id);

-- Keeps shift_id in step with shift_department_id. Runs before the audit
-- trigger (triggers fire in name order, and 'a' sorts before 's'), so the
-- audit row can rely on it.
create or replace function public.a_roster_sync_assignment_shift()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  select sd.shift_id into new.shift_id
    from public.shift_departments sd
   where sd.id = new.shift_department_id;
  return new;
end $$;

drop trigger if exists a_shift_assignments_sync_shift on public.shift_assignments;
create trigger a_shift_assignments_sync_shift
  before insert or update of shift_department_id on public.shift_assignments
  for each row execute function public.a_roster_sync_assignment_shift();

-- ---------------------------------------------------------------------------
-- 8. shift_assignment_history - requirement 12.
--    Written only by the trigger below, which is SECURITY DEFINER and the sole
--    writer: the table has no insert/update/delete policy, so a client cannot
--    forge or erase an entry. Same design as public.audit_events.
-- ---------------------------------------------------------------------------
create table if not exists public.shift_assignment_history (
  id                uuid primary key default gen_random_uuid(),
  assignment_id     uuid not null,
  shift_id          uuid,
  department_id     uuid,
  duty_role_id      uuid,
  action            text not null check (action in ('assigned', 'reassigned', 'cleared', 'removed')),
  previous_staff_id uuid,
  new_staff_id      uuid,
  changed_by        uuid,
  reason            text,
  changed_at        timestamptz not null default now()
);

create index if not exists shift_assignment_history_assignment_idx
  on public.shift_assignment_history (assignment_id, changed_at desc);
create index if not exists shift_assignment_history_shift_idx
  on public.shift_assignment_history (shift_id, changed_at desc);
create index if not exists shift_assignment_history_staff_idx
  on public.shift_assignment_history (new_staff_id, changed_at desc);

-- ---------------------------------------------------------------------------
-- 9. updated_at maintenance
-- ---------------------------------------------------------------------------
create or replace function public.roster_touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['departments', 'duty_roles', 'shifts', 'shift_assignments'] loop
    execute format('drop trigger if exists %I_touch on public.%I', t, t);
    execute format(
      'create trigger %I_touch before update on public.%I
         for each row execute function public.roster_touch_updated_at()', t, t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 10. Assignment audit trail (requirement 12).
--
-- Every staff change on a published-or-later roster is recorded. Draft shifts
-- are excluded: a roster being built churns through dozens of picks, and
-- logging each one would bury the changes that matter - the ones made after
-- staff started relying on the published roster.
-- ---------------------------------------------------------------------------
create or replace function public.roster_log_assignment_change()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_shift_id     uuid;
  v_department_id uuid;
  v_status       text;
  v_action       text;
  v_prev         uuid;
  v_new          uuid;
  v_reason       text;
begin
  if tg_op = 'DELETE' then
    select sd.shift_id, sd.department_id, s.status
      into v_shift_id, v_department_id, v_status
      from public.shift_departments sd
      join public.shifts s on s.id = sd.shift_id
     where sd.id = old.shift_department_id;
    v_action := 'removed';
    v_prev   := old.staff_id;
    v_new    := null;
    v_reason := old.change_reason;
  else
    select sd.shift_id, sd.department_id, s.status
      into v_shift_id, v_department_id, v_status
      from public.shift_departments sd
      join public.shifts s on s.id = sd.shift_id
     where sd.id = new.shift_department_id;
    v_reason := new.change_reason;

    if tg_op = 'INSERT' then
      if new.staff_id is null then
        return new;                       -- an empty slot is not an event
      end if;
      v_action := 'assigned';
      v_prev   := null;
      v_new    := new.staff_id;
    else
      if new.staff_id is not distinct from old.staff_id then
        new.change_reason := null;
        return new;                       -- nothing staff-related changed
      end if;
      v_prev := old.staff_id;
      v_new  := new.staff_id;
      v_action := case
                    when new.staff_id is null then 'cleared'
                    when old.staff_id is null then 'assigned'
                    else 'reassigned'
                  end;
    end if;
  end if;

  if v_status is distinct from 'draft' then
    insert into public.shift_assignment_history (
      assignment_id, shift_id, department_id, duty_role_id,
      action, previous_staff_id, new_staff_id, changed_by, reason
    ) values (
      coalesce(new.id, old.id), v_shift_id, v_department_id,
      coalesce(new.duty_role_id, old.duty_role_id),
      v_action, v_prev, v_new, auth.uid(), nullif(trim(coalesce(v_reason, '')), '')
    );
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  new.change_reason := null;              -- consumed; never stored on the row
  return new;
end $$;

drop trigger if exists shift_assignments_audit on public.shift_assignments;
create trigger shift_assignments_audit
  before insert or update or delete on public.shift_assignments
  for each row execute function public.roster_log_assignment_change();

-- ---------------------------------------------------------------------------
-- 11. Conflict detection (requirement 10).
--
-- Returns every OTHER assignment that overlaps the given window for this staff
-- member. Deliberately a query, not a constraint: in a field hospital one
-- surgeon legitimately covers two departments in a single shift, so this warns
-- and requires an explicit, recorded override rather than refusing outright.
-- Cancelled shifts and vacant slots never conflict.
-- ---------------------------------------------------------------------------
create or replace function public.roster_staff_conflicts(
  p_staff_id      uuid,
  p_starts_at     timestamptz,
  p_ends_at       timestamptz,
  p_exclude_shift uuid default null
)
returns table (
  assignment_id   uuid,
  shift_id        uuid,
  shift_date      date,
  starts_at       timestamptz,
  ends_at         timestamptz,
  department_id   uuid,
  department_name text,
  duty_role_id    uuid,
  duty_role_name  text,
  shift_status    text
)
language sql
stable
security definer
set search_path = public
as $$
  select a.id, s.id, s.shift_date, s.starts_at, s.ends_at,
         d.id, d.name, r.id, r.name, s.status
    from public.shift_assignments a
    join public.shift_departments sd on sd.id = a.shift_department_id
    join public.shifts s             on s.id = sd.shift_id
    join public.departments d        on d.id = sd.department_id
    join public.duty_roles r         on r.id = a.duty_role_id
   where a.staff_id = p_staff_id
     and s.status <> 'cancelled'
     and (p_exclude_shift is null or s.id <> p_exclude_shift)
     and s.starts_at < p_ends_at
     and s.ends_at   > p_starts_at
   order by s.starts_at;
$$;

-- ---------------------------------------------------------------------------
-- 12. Eligible staff for a duty role (requirement 5).
--
-- Reuses the existing staff structure: profiles filtered by the RBAC roles the
-- duty role declares. An empty eligible_role_ids means the position is open to
-- any active staff member rather than to nobody.
-- ---------------------------------------------------------------------------
create or replace function public.roster_eligible_staff(p_duty_role_id uuid)
returns table (id uuid, name text, email text, role text)
language sql
stable
security definer
set search_path = public
as $$
  select p.id, p.name, p.email, p.role
    from public.profiles p
   where p.is_active
     and exists (
       select 1 from public.duty_roles dr
        where dr.id = p_duty_role_id
          and (cardinality(dr.eligible_role_ids) = 0
               or p.role = any (dr.eligible_role_ids))
     )
   order by p.name;
$$;

-- ---------------------------------------------------------------------------
-- 13. Row level security.
--
-- Reading is open to any signed-in user: staff need to know who is on duty,
-- and a roster no one can read is not a roster. Writing needs manage_roster,
-- publishing needs publish_roster, and the configuration tables (departments,
-- duty roles, templates) need configure_roster.
-- ---------------------------------------------------------------------------
do $$
declare
  t text;
  cfg text[] := array['departments', 'duty_roles', 'department_roles', 'shift_types'];
  ros text[] := array['shifts', 'shift_departments', 'shift_assignments'];
begin
  foreach t in array cfg || ros loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I_select on public.%I', t, t);
    execute format(
      'create policy %I_select on public.%I for select using (auth.uid() is not null)', t, t);
  end loop;

  foreach t in array cfg loop
    execute format('drop policy if exists %I_write on public.%I', t, t);
    execute format(
      'create policy %I_write on public.%I for all
         using (public.has_permission(''configure_roster''))
         with check (public.has_permission(''configure_roster''))', t, t);
  end loop;

  foreach t in array ros loop
    execute format('drop policy if exists %I_write on public.%I', t, t);
    execute format(
      'create policy %I_write on public.%I for all
         using (public.has_permission(''manage_roster''))
         with check (public.has_permission(''manage_roster''))', t, t);
  end loop;
end $$;

-- The change trail is narrower than the roster itself. Knowing who is on duty
-- is everyone's business; knowing that a named colleague was pulled off a shift
-- and why is not. 20260904210000_audit_events_table.sql moved administrative
-- trails behind view_audit_logs for exactly this reason, and this follows it.
alter table public.shift_assignment_history enable row level security;

drop policy if exists shift_assignment_history_select on public.shift_assignment_history;
create policy shift_assignment_history_select
  on public.shift_assignment_history for select
  using (
    public.has_permission('manage_roster')
    or public.has_permission('view_audit_logs')
  );

-- No insert, update or delete policy: the SECURITY DEFINER trigger is the only
-- writer, so a client can neither forge nor erase an entry.

-- Publishing is a distinct privilege. A user with manage_roster may build and
-- edit a roster; moving it out of draft needs publish_roster.
create or replace function public.roster_guard_publish()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status is distinct from old.status
     and old.status = 'draft'
     and new.status <> 'cancelled'
     and not public.has_permission('publish_roster') then
    raise exception 'You do not have permission to publish a roster.'
      using errcode = '42501';
  end if;
  if new.status = 'published' and old.status = 'draft' then
    new.published_by := coalesce(new.published_by, auth.uid());
    new.published_at := coalesce(new.published_at, now());
  end if;
  return new;
end $$;

drop trigger if exists shifts_publish_guard on public.shifts;
create trigger shifts_publish_guard
  before update on public.shifts
  for each row execute function public.roster_guard_publish();

-- ---------------------------------------------------------------------------
-- 14. Seed departments from the facility units that already exist, so the
--     roster starts out describing this hospital rather than an empty shell.
--     Each seeded row keeps a soft link back to the unit it represents.
-- ---------------------------------------------------------------------------
insert into public.departments (name, code, kind, unit_type, unit_id, sort_order)
select w.name, w.code, 'ward', 'ward', w.id, 100
  from public.wards w
 where coalesce(w.is_active, true)
on conflict (lower(code)) do nothing;

insert into public.departments (name, code, kind, unit_type, unit_id, sort_order)
select o.name, o.code, 'operating_theater', 'operation_theater', o.id, 10
  from public.operation_theaters o
 where coalesce(o.is_active, true)
on conflict (lower(code)) do nothing;

insert into public.departments (name, code, kind, unit_type, unit_id, sort_order)
select c.name, c.code, 'outpatient', 'outpatient_clinic', c.id, 200
  from public.outpatient_clinics c
 where coalesce(c.is_active, true)
on conflict (lower(code)) do nothing;

-- Fallbacks. On a fresh install the wards and operation_theaters tables are
-- still empty, so the seeds above produce nothing and the hospital would open
-- with no theatre and no ward to roster. These fill that gap only when the
-- unit tables did not already supply a department of that kind.
insert into public.departments (name, code, kind, sort_order)
select 'Operating Theatre', 'OT', 'operating_theater', 10
 where not exists (
   select 1 from public.departments where kind = 'operating_theater'
 )
on conflict (lower(code)) do nothing;

insert into public.departments (name, code, kind, sort_order)
select 'Inpatient Ward', 'WARD', 'ward', 100
 where not exists (
   select 1 from public.departments where kind = 'ward'
 )
on conflict (lower(code)) do nothing;

-- Departments that are portals or physical areas rather than master-data rows.
insert into public.departments (name, code, kind, sort_order) values
  ('Emergency Department', 'ED',       'emergency',  20),
  ('Intensive Care Unit',  'ICU',      'icu',        30),
  ('Recovery / PACU',      'PACU',     'recovery',   40),
  ('Outpatient Department','OPD',      'outpatient', 210),
  ('Laboratory',           'LAB',      'laboratory', 300),
  ('Radiology',            'RAD',      'radiology',  310),
  ('Pharmacy',             'PHARM',    'pharmacy',   320)
on conflict (lower(code)) do nothing;

-- ---------------------------------------------------------------------------
-- 15. Seed duty roles. eligible_role_ids holds public.roles ids; an empty
--     array means any active staff member may fill the position (used where
--     the hospital has no matching RBAC role yet, e.g. technicians).
-- ---------------------------------------------------------------------------
insert into public.duty_roles (name, description, eligible_role_ids) values
  ('Surgeon on Duty',         'Lead surgeon responsible for the theatre list',        array['surgeon', 'doctor']),
  ('Anesthesiologist on Duty','Anesthesia cover for the theatre and recovery',        array['anesthetist', 'doctor']),
  ('Team Leader',             'Coordinates the theatre team for the shift',           array['nurse']),
  ('Scrub Nurse',             'Sterile field, instruments and counts',                array['nurse']),
  ('Circulating Nurse',       'Non-sterile theatre support and documentation',        array['nurse']),
  ('Anesthesia Technician',   'Prepares and checks anesthesia equipment',             array[]::text[]),
  ('Recovery Nurse',          'PACU recovery and handover',                           array['nurse']),
  ('Doctor',                  'Ward medical cover',                                   array['doctor', 'surgeon']),
  ('Nurse',                   'Bedside nursing care',                                 array['nurse']),
  ('Charge Nurse',            'Senior nurse accountable for the unit',                array['nurse']),
  ('Resident on Duty',        'Resident covering the unit',                           array['doctor']),
  ('Consultant on Duty',      'Consultant available for escalation',                  array['doctor', 'surgeon']),
  ('Emergency Physician',     'Emergency department medical lead',                    array['doctor']),
  ('Triage Nurse',            'Triage and initial assessment',                        array['nurse'])
on conflict (lower(name)) do nothing;

-- ---------------------------------------------------------------------------
-- 16. Seed department templates by department kind, so every seeded ward, OT
--     and clinic starts with the roles it normally staffs. Editing a shift
--     never writes back here (requirement 6).
-- ---------------------------------------------------------------------------
do $$
declare
  spec record;
begin
  for spec in
    select * from (values
      -- kind,                role name,                  required, multiple, order
      ('operating_theater', 'Surgeon on Duty',          true,  false, 1),
      ('operating_theater', 'Anesthesiologist on Duty', true,  false, 2),
      ('operating_theater', 'Team Leader',              true,  false, 3),
      ('operating_theater', 'Scrub Nurse',              true,  false, 4),
      ('operating_theater', 'Circulating Nurse',        true,  false, 5),
      ('operating_theater', 'Anesthesia Technician',    true,  false, 6),
      ('operating_theater', 'Recovery Nurse',           true,  false, 7),

      ('ward',              'Doctor',                   true,  false, 1),
      ('ward',              'Charge Nurse',             false, false, 2),
      ('ward',              'Nurse',                    true,  true,  3),

      ('icu',               'Consultant on Duty',       true,  false, 1),
      ('icu',               'Resident on Duty',         true,  false, 2),
      ('icu',               'Charge Nurse',             true,  false, 3),
      ('icu',               'Nurse',                    true,  true,  4),

      ('emergency',         'Emergency Physician',      true,  false, 1),
      ('emergency',         'Resident on Duty',         false, true,  2),
      ('emergency',         'Charge Nurse',             true,  false, 3),
      ('emergency',         'Triage Nurse',             true,  false, 4),
      ('emergency',         'Nurse',                    true,  true,  5),

      ('recovery',          'Recovery Nurse',           true,  true,  1),
      ('recovery',          'Anesthesiologist on Duty', false, false, 2),

      ('outpatient',        'Doctor',                   true,  false, 1),
      ('outpatient',        'Nurse',                    true,  true,  2)
    ) as t(kind, role_name, is_required, allow_multiple, sort_order)
  loop
    insert into public.department_roles
      (department_id, duty_role_id, is_required, allow_multiple, sort_order)
    select d.id, r.id, spec.is_required, spec.allow_multiple, spec.sort_order
      from public.departments d
      join public.duty_roles r on lower(r.name) = lower(spec.role_name)
     where d.kind = spec.kind
    on conflict (department_id, duty_role_id) do nothing;
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 17. Realtime. The roster dashboard answers "who is on duty right now", so it
--     has to reflect a reassignment without a manual refresh.
-- ---------------------------------------------------------------------------
do $$
begin
  alter publication supabase_realtime add table
    public.departments,
    public.duty_roles,
    public.department_roles,
    public.shift_types,
    public.shifts,
    public.shift_departments,
    public.shift_assignments,
    public.shift_assignment_history;
exception when others then
  null;
end $$;
