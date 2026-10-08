-- A patient has a medical record number.
--
-- Until now every "MRN" the app printed was the first eight characters of
-- patients.id, a UUID: not unique, not checkable, and not something anyone
-- can read over a phone or write on a wristband. This gives every patient a
-- real one.
--
-- Format: eight digits, a seven-digit serial and a check digit, e.g.
-- 10000011. The serial comes from patient_mrn_seq, starting at 1000001 so
-- that no MRN has a leading zero for a spreadsheet to drop. The check digit
-- is mod 11 over weights 8..2 (the NHS number's scheme, shortened): it
-- catches every single mistyped digit and every swap of two neighbouring
-- digits. A serial whose check would be 10 has no digit to write, so it is
-- skipped; about one serial in eleven is.
--
-- The database issues the number. An insert gets the next one whatever it
-- sent, and an update cannot change it: a record number that moves is two
-- records to whoever wrote the old one down. A merged record keeps its own.
--
-- lib/data/models/medical_record_number.dart computes the same check digit;
-- the two must not drift.

-- ---------------------------------------------------------------------------
-- The check digit
-- ---------------------------------------------------------------------------

-- The check digit for a seven-digit serial, or null when the serial has none
-- (its remainder makes 10) or is not seven digits.
create or replace function public.mrn_check_digit(p_serial text)
returns int
language sql
immutable
strict
set search_path = ''
as $$
  select case
    when p_serial !~ '^[0-9]{7}$' then null
    when s.r = 0 then 0
    when s.r = 1 then null
    else 11 - s.r
  end
  from (
    select sum(substr(p_serial, i, 1)::int * (9 - i)) % 11 as r
    from generate_series(1, 7) as i
    where p_serial ~ '^[0-9]{7}$'
  ) as s;
$$;

-- Whether p_mrn is eight digits, has no leading zero, and its last digit is
-- the check digit of the first seven.
create or replace function public.mrn_is_valid(p_mrn text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(
    p_mrn ~ '^[1-9][0-9]{7}$'
      and public.mrn_check_digit(left(p_mrn, 7)) = right(p_mrn, 1)::int,
    false
  );
$$;

-- ---------------------------------------------------------------------------
-- The serial
-- ---------------------------------------------------------------------------

create sequence if not exists public.patient_mrn_seq
  as int
  start with 1000001
  minvalue 1000001
  maxvalue 9999999
  no cycle;

-- The next MRN: the next serial that has a check digit, with it appended.
-- Only the insert trigger calls it; nobody else draws numbers.
create or replace function public.next_patient_mrn()
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_serial text;
  v_check int;
begin
  loop
    v_serial := nextval('public.patient_mrn_seq')::text;
    v_check := public.mrn_check_digit(v_serial);
    if v_check is not null then
      return v_serial || v_check::text;
    end if;
  end loop;
end;
$$;

revoke all on function public.next_patient_mrn() from public, anon, authenticated;
revoke all on sequence public.patient_mrn_seq from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- The column, and the patients already registered
-- ---------------------------------------------------------------------------

alter table public.patients add column if not exists mrn text;

-- Oldest first, so the numbers follow registration. Without the touch
-- trigger, the backfill would make every record "just updated" and reorder
-- the directory.
alter table public.patients disable trigger patients_touch_updated_at;

do $$
declare
  v_id uuid;
begin
  for v_id in
    select id from public.patients where mrn is null order by created_at, id
  loop
    update public.patients set mrn = public.next_patient_mrn() where id = v_id;
  end loop;
end;
$$;

alter table public.patients enable trigger patients_touch_updated_at;

alter table public.patients alter column mrn set not null;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'patients_mrn_key'
  ) then
    alter table public.patients add constraint patients_mrn_key unique (mrn);
  end if;
  if not exists (
    select 1 from pg_constraint where conname = 'patients_mrn_valid'
  ) then
    alter table public.patients
      add constraint patients_mrn_valid check (public.mrn_is_valid(mrn));
  end if;
end;
$$;

comment on column public.patients.mrn is
  'Medical record number: 7-digit serial + mod-11 check digit, issued on insert, never changed.';

-- ---------------------------------------------------------------------------
-- Issued on insert, kept on update
-- ---------------------------------------------------------------------------

create or replace function public.patients_issue_mrn()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.mrn := public.next_patient_mrn();
  return new;
end;
$$;

create or replace function public.patients_mrn_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.mrn is distinct from old.mrn then
    raise exception 'A medical record number is never changed (patient %)', old.id
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

revoke all on function public.patients_issue_mrn() from public, anon, authenticated;
revoke all on function public.patients_mrn_guard() from public, anon, authenticated;

drop trigger if exists patients_issue_mrn on public.patients;
create trigger patients_issue_mrn
  before insert on public.patients
  for each row execute function public.patients_issue_mrn();

drop trigger if exists patients_mrn_guard on public.patients;
create trigger patients_mrn_guard
  before update of mrn on public.patients
  for each row execute function public.patients_mrn_guard();
