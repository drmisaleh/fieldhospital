-- Migration: 20260915600000_inherit_service_line.sql
-- Description: An encounter opened from another inherits its service line.
--
-- The disposition functions open an admission as a new encounter whose
-- parent_encounter_id is the ER or OPD visit. That visit carries the
-- service line chosen at registration (e.g. Maternity); without this the
-- admission would start on no line and the patient would drop out of the
-- team's census. Only an insert that names no line of its own inherits, so a
-- line chosen at admission still wins. encounters_sync_unit is otherwise
-- unchanged from 20260915300000.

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
    -- An admission opened from an ER or OPD visit stays with that visit's team.
    if new.service_line_id is null and new.parent_encounter_id is not null then
      select service_line_id into new.service_line_id
        from public.encounters where id = new.parent_encounter_id;
    end if;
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
