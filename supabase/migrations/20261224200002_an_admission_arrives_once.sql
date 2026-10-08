-- An admission arrives once, when it arrives, and a patient holds one bed.
--
-- A booked admission was checked in by editing the encounter: the form
-- filled the arrival time with the date the admission was booked on, so a
-- patient booked on Monday and arriving on Thursday had been "in" since
-- Monday, and checking in before the booked hour recorded an arrival in
-- the future. Nothing stopped a patient having two admissions open in two
-- beds at once.
--
-- check_in_admission marks a booked admission arrived, now, by the
-- database's clock, into the ward and bed given (or those it was booked
-- with); the bed is checked as any other (encounters_take_bed). A patient
-- already in a bed on another admission is refused (hint open_admission,
-- that admission's id in the detail), and a unique index makes that hold
-- when two desks admit at once.

create or replace function public.guard_one_admission()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_open uuid;
begin
  if new.type <> 'admission'
     or new.discharge_date_time is not null
     or new.cancelled_at is not null
     or coalesce(new.is_no_show, false)
     or coalesce(new.is_admission_scheduled, false) then
    return new;
  end if;
  select e.id into v_open
    from public.encounters e
   where e.patient_id = new.patient_id
     and e.id <> new.id
     and e.type = 'admission'
     and e.discharge_date_time is null
     and e.cancelled_at is null
     and coalesce(e.is_no_show, false) = false
     and coalesce(e.is_admission_scheduled, false) = false
   limit 1;
  if v_open is not null then
    raise exception 'This patient is already admitted, in another bed.'
      using hint = 'open_admission', detail = v_open::text;
  end if;
  return new;
end;
$$;

drop trigger if exists encounters_one_admission on public.encounters;
create trigger encounters_one_admission
  before insert or update on public.encounters
  for each row execute function public.guard_one_admission();

create unique index if not exists encounters_one_bed_per_patient
  on public.encounters (patient_id)
  where type = 'admission'
    and discharge_date_time is null
    and cancelled_at is null
    and coalesce(is_no_show, false) = false
    and coalesce(is_admission_scheduled, false) = false;

create or replace function public.check_in_admission(
  p_encounter_id uuid,
  p_ward_id uuid default null,
  p_bed text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc public.encounters%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Sign in to check a patient in.' using errcode = '42501';
  end if;
  if not public.has_permission('edit_encounter') then
    raise exception 'Checking a patient in requires the edit_encounter permission.'
      using errcode = '42501';
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Encounter % not found', p_encounter_id;
  end if;
  if v_enc.type <> 'admission'
     or v_enc.discharge_date_time is not null
     or v_enc.cancelled_at is not null
     or not coalesce(v_enc.is_admission_scheduled, false) then
    raise exception 'Only a booked admission is checked in.' using hint = 'not_booked';
  end if;
  if p_ward_id is not null and not exists (select 1 from public.wards where id = p_ward_id and is_active) then
    raise exception 'That ward is not in use.';
  end if;

  update public.encounters
     set is_admission_scheduled = false,
         is_no_show = false,
         admission_date_time = now(),
         ward_id = coalesce(p_ward_id, ward_id),
         ward_number = coalesce(p_ward_id::text, ward_number),
         bed_number = coalesce(public.normalise_bed(p_bed), bed_number)
   where id = p_encounter_id;
end;
$$;

revoke all on function public.check_in_admission(uuid, uuid, text) from public, anon;
grant execute on function public.check_in_admission(uuid, uuid, text) to authenticated;
