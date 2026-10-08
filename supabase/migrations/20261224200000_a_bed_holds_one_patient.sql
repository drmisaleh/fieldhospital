-- A bed holds one patient.
--
-- encounters.bed_number was free text: nothing stopped two patients being
-- put in one bed, or in bed 40 of a 20-bed ward, and the ward board showed
-- the second only as "unplaced". "Bed 12", "12" and "bed12" were three
-- beds, and "A3" and "B3" both read as bed 3.
--
-- A ward's beds are numbered 1 to its capacity (wards.capacity). An
-- admission's bed is now kept as that number, "Bed 12" and "#12" read as
-- 12, or as Overflow - a trolley or corridor place when every bed is taken,
-- which holds no bed and is never refused. Anything else is refused (hint
-- bed_format), as is a number past the ward's beds (bed_not_on_ward). A bed
-- an arrived, open admission already holds is refused (hint bed_taken, the
-- holder's id in the detail), and a unique index makes that hold when two
-- desks admit at once.
--
-- The trigger runs after encounters_sync_unit (trigger names run in
-- order), so a ward given by name has its id by then.

create or replace function public.normalise_bed(p_bed text)
returns text
language sql
immutable
as $$
  select case
    when p_bed is null or btrim(p_bed) = '' then null
    when lower(btrim(p_bed)) in ('overflow', 'corridor', 'trolley') then 'Overflow'
    when regexp_replace(lower(btrim(p_bed)), '^(bed|#)\s*#?\s*', '') ~ '^[0-9]+$'
      then (regexp_replace(lower(btrim(p_bed)), '^(bed|#)\s*#?\s*', '')::int)::text
    else btrim(p_bed)
  end;
$$;

create or replace function public.encounters_take_bed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_capacity int;
  v_holder uuid;
begin
  if new.type <> 'admission' then
    return new;
  end if;

  new.bed_number := public.normalise_bed(new.bed_number);
  if new.bed_number is null or new.bed_number = 'Overflow' then
    return new;
  end if;
  if tg_op = 'UPDATE'
     and new.bed_number is not distinct from old.bed_number
     and new.ward_id is not distinct from old.ward_id
     and new.discharge_date_time is not distinct from old.discharge_date_time
     and new.cancelled_at is not distinct from old.cancelled_at
     and new.is_admission_scheduled is not distinct from old.is_admission_scheduled
     and new.is_no_show is not distinct from old.is_no_show then
    return new;
  end if;

  if new.bed_number !~ '^[0-9]+$' then
    raise exception 'Bed "%" is not a bed: give the bed''s number, or Overflow.', new.bed_number
      using hint = 'bed_format';
  end if;

  if new.ward_id is not null then
    select capacity into v_capacity from public.wards where id = new.ward_id;
    if coalesce(v_capacity, 0) > 0 and new.bed_number::int > v_capacity then
      raise exception 'The ward has % beds; there is no bed %.', v_capacity, new.bed_number
        using hint = 'bed_not_on_ward';
    end if;

    -- Only an arrived, open admission holds a bed.
    if new.discharge_date_time is null
       and new.cancelled_at is null
       and coalesce(new.is_no_show, false) = false
       and coalesce(new.is_admission_scheduled, false) = false then
      select e.id into v_holder
        from public.encounters e
       where e.ward_id = new.ward_id
         and e.bed_number = new.bed_number
         and e.type = 'admission'
         and e.id <> new.id
         and e.discharge_date_time is null
         and e.cancelled_at is null
         and coalesce(e.is_no_show, false) = false
         and coalesce(e.is_admission_scheduled, false) = false
       limit 1;
      if v_holder is not null then
        raise exception 'Bed % is taken.', new.bed_number
          using hint = 'bed_taken', detail = v_holder::text;
      end if;
    end if;
  end if;
  return new;
end;
$$;

update public.encounters
   set bed_number = public.normalise_bed(bed_number)
 where type = 'admission'
   and bed_number is distinct from public.normalise_bed(bed_number);

drop trigger if exists encounters_take_bed on public.encounters;
create trigger encounters_take_bed
  before insert or update on public.encounters
  for each row execute function public.encounters_take_bed();

create unique index if not exists encounters_one_patient_per_bed
  on public.encounters (ward_id, bed_number)
  where type = 'admission'
    and discharge_date_time is null
    and cancelled_at is null
    and coalesce(is_no_show, false) = false
    and coalesce(is_admission_scheduled, false) = false
    and bed_number ~ '^[0-9]+$';
