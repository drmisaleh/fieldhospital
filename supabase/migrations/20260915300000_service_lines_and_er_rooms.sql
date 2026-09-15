-- Migration: 20260915300000_service_lines_and_er_rooms.sql
-- Description: Service lines, ER rooms, and a real ward reference on
-- encounters. Groundwork for routing patients to a team's own units (the
-- first being Maternity) without naming any team in code.
--
--   - service_lines: a clinical team that owns units — 'Maternity' today,
--     'Paediatrics' or 'Burns' tomorrow — created by an admin, never
--     hardcoded. eligible_genders gates who may belong to it (empty = anyone).
--     min_age/max_age are advisory: the client uses them to suggest a line,
--     the database does not refuse on age, so a clinician can still route a
--     14-year-old in labour to Maternity.
--   - er_rooms: the ER is no longer one undivided list. Rooms (Red, Yellow,
--     Maternity ER…) are rows. A room is where the patient is; triage stays
--     how sick they are. default_triage only lets registration suggest a room.
--   - wards, outpatient_clinics, er_rooms gain service_line_id: null is a
--     general unit, set is that team's unit.
--   - wards gain gender_restriction (null = mixed; 'female' = a female ward)
--     and overflow_ward_ids: where the ward's patients go when it is full,
--     e.g. Maternity -> {Female Ward}.
--   - encounters gain:
--       ward_id          the bed's ward, as a real reference. ward_number
--                        stays and clients keep writing it; a trigger resolves
--                        it to ward_id whether it holds the ward's id or its
--                        name (disposition writes the name, other paths the id).
--       er_room_id       the ER room.
--       service_line_id  the team that owns the patient. Separate from the
--                        bed: a Maternity patient in the Female Ward because
--                        Maternity was full is still Maternity's.
--       is_outlier       maintained by the trigger: the patient's bed is not
--                        in their own team's ward. Not written by clients.
--   - The trigger refuses a ward whose gender_restriction does not match the
--     patient, and a service line the patient is not eligible for — checked
--     only when the ward or line changes, so legacy rows are never re-judged.
--   - departments.unit_type gains 'er_room' so the roster can staff a room.

-- ---------------------------------------------------------------------------
-- 1. service_lines
-- ---------------------------------------------------------------------------
create table if not exists public.service_lines (
  id               uuid primary key default gen_random_uuid(),
  name             text not null,
  code             text not null,
  eligible_genders public.gender[] not null default '{}',
  min_age          int check (min_age is null or min_age >= 0),
  max_age          int check (max_age is null or max_age >= 0),
  color            text,
  sort_order       int not null default 0,
  is_active        boolean not null default true,
  created_at       timestamptz not null default now(),
  history          jsonb not null default '[]'::jsonb,

  constraint service_lines_age_range check (
    min_age is null or max_age is null or min_age <= max_age
  )
);

create unique index if not exists service_lines_code_key
  on public.service_lines (lower(trim(code)));
create index if not exists service_lines_is_active_idx
  on public.service_lines (is_active);

-- ---------------------------------------------------------------------------
-- 2. er_rooms
-- ---------------------------------------------------------------------------
create table if not exists public.er_rooms (
  id              uuid primary key default gen_random_uuid(),
  name            text not null,
  code            text not null,
  capacity        int not null default 0 check (capacity >= 0),
  default_triage  public.er_triage_level,
  service_line_id uuid references public.service_lines (id) on delete restrict,
  color           text,
  sort_order      int not null default 0,
  is_active       boolean not null default true,
  created_at      timestamptz not null default now(),
  history         jsonb not null default '[]'::jsonb
);

create unique index if not exists er_rooms_code_key
  on public.er_rooms (lower(trim(code)));
create index if not exists er_rooms_is_active_idx on public.er_rooms (is_active);
create index if not exists er_rooms_service_line_idx on public.er_rooms (service_line_id);

-- ---------------------------------------------------------------------------
-- 3. wards and outpatient_clinics
-- ---------------------------------------------------------------------------
alter table public.wards
  add column if not exists service_line_id uuid
    references public.service_lines (id) on delete restrict,
  add column if not exists gender_restriction public.gender,
  add column if not exists overflow_ward_ids uuid[] not null default '{}';

create index if not exists wards_service_line_idx on public.wards (service_line_id);

alter table public.outpatient_clinics
  add column if not exists service_line_id uuid
    references public.service_lines (id) on delete restrict;

create index if not exists outpatient_clinics_service_line_idx
  on public.outpatient_clinics (service_line_id);

-- An array cannot carry a foreign key, so the overflow list is checked here:
-- every id must be a ward, never the ward itself, and never repeated.
create or replace function public.wards_check_overflow()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_missing uuid;
begin
  if new.overflow_ward_ids is null then
    new.overflow_ward_ids := '{}';
  end if;
  if new.id = any(new.overflow_ward_ids) then
    raise exception 'A ward cannot overflow into itself.' using errcode = '22023';
  end if;
  if cardinality(new.overflow_ward_ids)
     <> (select count(distinct x) from unnest(new.overflow_ward_ids) as x) then
    raise exception 'An overflow ward is listed twice.' using errcode = '22023';
  end if;
  select x into v_missing
    from unnest(new.overflow_ward_ids) as x
   where not exists (select 1 from public.wards w where w.id = x)
   limit 1;
  if found then
    raise exception 'Overflow ward % does not exist.', v_missing using errcode = '23503';
  end if;
  return new;
end;
$$;

drop trigger if exists wards_check_overflow on public.wards;
create trigger wards_check_overflow
  before insert or update of overflow_ward_ids on public.wards
  for each row execute function public.wards_check_overflow();

-- ---------------------------------------------------------------------------
-- 4. encounters
-- ---------------------------------------------------------------------------
alter table public.encounters
  add column if not exists ward_id uuid references public.wards (id) on delete restrict,
  add column if not exists er_room_id uuid references public.er_rooms (id) on delete restrict,
  add column if not exists service_line_id uuid
    references public.service_lines (id) on delete restrict,
  add column if not exists is_outlier boolean not null default false;

create index if not exists encounters_ward_id_idx on public.encounters (ward_id);
create index if not exists encounters_er_room_id_idx on public.encounters (er_room_id);
create index if not exists encounters_service_line_idx on public.encounters (service_line_id);

-- ward_number holds a ward's id on some paths and its name on others. Resolve
-- either: the id first, then a unique name, then a unique code. Active wards
-- win a tie with retired ones; anything still ambiguous resolves to null
-- rather than to a guess.
create or replace function public.resolve_ward_id(p_ward text)
returns uuid
language plpgsql
stable
set search_path = public
as $$
declare
  v_key text := lower(trim(coalesce(p_ward, '')));
  v_ids uuid[];
begin
  if v_key = '' then
    return null;
  end if;

  if v_key ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    if exists (select 1 from public.wards where id = v_key::uuid) then
      return v_key::uuid;
    end if;
  end if;

  select array_agg(id) into v_ids
    from public.wards where lower(trim(name)) = v_key;
  if cardinality(v_ids) = 1 then
    return v_ids[1];
  end if;
  if cardinality(v_ids) > 1 then
    select array_agg(id) into v_ids
      from public.wards where lower(trim(name)) = v_key and is_active;
    return case when cardinality(v_ids) = 1 then v_ids[1] end;
  end if;

  select array_agg(id) into v_ids
    from public.wards where lower(trim(code)) = v_key;
  return case when cardinality(v_ids) = 1 then v_ids[1] end;
end;
$$;

-- Keeps ward_id in step with ward_number, derives is_outlier, and refuses a
-- ward or service line the patient does not fit. A client that sets ward_id
-- itself is taken at its word; otherwise ward_number is resolved.
create or replace function public.encounters_sync_unit()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_gender       public.gender;
  v_restriction  public.gender;
  v_ward_line    uuid;
  v_eligible     public.gender[];
  v_ward_changed boolean;
  v_line_changed boolean;
begin
  if tg_op = 'INSERT' then
    if new.ward_id is null then
      new.ward_id := public.resolve_ward_id(new.ward_number);
    end if;
    v_ward_changed := new.ward_id is not null;
    v_line_changed := new.service_line_id is not null;
  else
    if new.ward_id is not distinct from old.ward_id
       and new.ward_number is distinct from old.ward_number then
      new.ward_id := public.resolve_ward_id(new.ward_number);
    end if;
    v_ward_changed := new.ward_id is distinct from old.ward_id;
    v_line_changed := new.service_line_id is distinct from old.service_line_id;
  end if;

  if v_ward_changed or v_line_changed then
    select gender into v_gender from public.patients where id = new.patient_id;
  end if;

  if new.ward_id is not null then
    select gender_restriction, service_line_id
      into v_restriction, v_ward_line
      from public.wards where id = new.ward_id;
    if v_ward_changed and v_restriction is not null
       and v_gender is distinct from v_restriction then
      raise exception 'This ward admits % patients only.', v_restriction
        using errcode = 'P0001';
    end if;
  end if;

  if v_line_changed and new.service_line_id is not null then
    select eligible_genders into v_eligible
      from public.service_lines where id = new.service_line_id;
    if cardinality(v_eligible) > 0 and not (v_gender = any(v_eligible)) then
      raise exception 'This patient is not eligible for that service line.'
        using errcode = 'P0001';
    end if;
  end if;

  new.is_outlier := new.service_line_id is not null
                and new.ward_id is not null
                and v_ward_line is distinct from new.service_line_id;
  return new;
end;
$$;

drop trigger if exists encounters_sync_unit on public.encounters;
create trigger encounters_sync_unit
  before insert or update of ward_number, ward_id, service_line_id, patient_id
  on public.encounters
  for each row execute function public.encounters_sync_unit();

-- Backfill the existing rows through the trigger. No ward has a restriction
-- and no encounter a service line yet, so its checks have nothing to refuse;
-- it only resolves ward_number to ward_id.
update public.encounters
   set ward_id = public.resolve_ward_id(ward_number)
 where ward_id is null
   and ward_number is not null
   and trim(ward_number) <> '';

-- ---------------------------------------------------------------------------
-- 5. Roster departments can stand for an ER room
-- ---------------------------------------------------------------------------
alter table public.departments drop constraint if exists departments_unit_type_check;
alter table public.departments add constraint departments_unit_type_check
  check (unit_type in ('ward', 'operation_theater', 'outpatient_clinic', 'er_room'));

-- ---------------------------------------------------------------------------
-- 6. RLS: read by everyone signed in, written by admins — as wards are.
-- ---------------------------------------------------------------------------
alter table public.service_lines enable row level security;
alter table public.er_rooms enable row level security;

drop policy if exists service_lines_select on public.service_lines;
create policy service_lines_select on public.service_lines
  for select using (auth.uid() is not null);
drop policy if exists service_lines_write on public.service_lines;
create policy service_lines_write on public.service_lines for all
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists er_rooms_select on public.er_rooms;
create policy er_rooms_select on public.er_rooms
  for select using (auth.uid() is not null);
drop policy if exists er_rooms_write on public.er_rooms;
create policy er_rooms_write on public.er_rooms for all
  using (public.is_admin()) with check (public.is_admin());

-- ---------------------------------------------------------------------------
-- 7. Realtime: portals group by these, so a new room or line shows at once.
-- ---------------------------------------------------------------------------
do $$
begin
  alter publication supabase_realtime add table public.service_lines, public.er_rooms;
exception when duplicate_object then
  null;
end $$;
