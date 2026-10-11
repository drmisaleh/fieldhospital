-- Migration: 20261230200000_a_blood_group_comes_from_a_grouping.sql
-- Description: patients.blood_group is written only by a documented source.
--
-- Registration asked for a blood group and saved whatever was picked. The
-- chart headers, the theatre list and the printouts then showed it as the
-- patient's group, with nothing behind it: no specimen, no one who grouped it.
-- A group typed from a patient's memory or an old card is exactly the one a
-- transfusion must not trust.
--
-- The reported group now comes only from record_blood_group (a determination
-- from a named specimen, which keeps patients.blood_group in step since
-- 20261031100000) and from a merge or its undo, which carry a group between
-- records. Those are definer functions. A signed-in client's insert or update
-- leaves the column as it was: null for a new patient, unchanged otherwise.
-- Kept rather than refused because a client saving a patient's other details
-- sends the whole row, and the group it read may be older than the lab's.
--
-- Groups already on record are left as they are.
--
-- DATABASE IMPACT
--   triggers       patients_blood_group_guard (before insert or update)
--   schema / data  no change

create or replace function public.patients_blood_group_guard()
returns trigger language plpgsql set search_path = public as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.blood_group := null;
  else
    new.blood_group := old.blood_group;
  end if;
  return new;
end;
$$;

drop trigger if exists patients_blood_group_guard on public.patients;
create trigger patients_blood_group_guard
  before insert or update on public.patients
  for each row execute function public.patients_blood_group_guard();
