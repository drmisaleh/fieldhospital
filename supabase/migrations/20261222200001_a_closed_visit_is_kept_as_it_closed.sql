-- A closed visit is kept as it closed.
--
-- 20261222200000 stopped a closed encounter taking new orders, plans,
-- prescriptions, diagnoses and notes, but the encounter row itself still
-- took any edit: a discharged ER visit could be re-triaged, moved to
-- another room, given another arrival time or ICRC ID, straight from the
-- app or through retriage_encounter. Now a signed-in user changes nothing
-- on a closed visit (discharged, or cancelled as opened in error). A
-- correction reopens it first - revert_encounter_discharge, which takes
-- close_encounter and a reason - and so leaves a trace.
--
-- The database's own functions (security definer, so not running as
-- authenticated) still write a closed row: reverting the discharge, the
-- discharge itself, the follow-up it books, setting the attending. Writes
-- with no signed-in user (seeds, maintenance) pass, as the encounter guard
-- lets them.
--
-- retriage_encounter also refuses a closed visit and one that is not an ER
-- visit (triage is the ER's; every triaged encounter is one), and reads the
-- level as the enum spells it: it lower-cased the text first, so
-- 'nonUrgent' became 'nonurgent', no such level, and re-triaging a patient
-- Green always failed.

create or replace function public.guard_closed_encounter_row()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is null or current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if old.discharge_date_time is null and old.cancelled_at is null then
    return new;
  end if;
  -- active_until is kept by its own trigger from the other columns.
  if (to_jsonb(new) - 'active_until') is distinct from (to_jsonb(old) - 'active_until') then
    raise exception 'This visit is closed and is kept as it closed.'
      using hint = 'encounter_closed',
            detail = 'Revert the discharge, with a reason, to change it.';
  end if;
  return new;
end;
$$;

drop trigger if exists encounters_guard_closed_row on public.encounters;
create trigger encounters_guard_closed_row
  before update on public.encounters
  for each row execute function public.guard_closed_encounter_row();

create or replace function public.retriage_encounter(
  p_encounter_id uuid,
  p_new_level text,
  p_reason text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_parsed_level public.er_triage_level;
  v_enc public.encounters%rowtype;
begin
  if not public.has_permission('triage_patient') then
    raise exception 'Changing triage level requires triage_patient permission';
  end if;

  select e.enumlabel::public.er_triage_level
    into v_parsed_level
    from pg_enum e
   where e.enumtypid = 'public.er_triage_level'::regtype
     and lower(e.enumlabel) = lower(trim(coalesce(p_new_level, '')));
  if v_parsed_level is null then
    raise exception 'Invalid triage level: %', p_new_level;
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Encounter % not found', p_encounter_id;
  end if;
  if v_enc.type <> 'er' then
    raise exception 'Only an ER visit is triaged.' using hint = 'not_er';
  end if;
  if v_enc.discharge_date_time is not null or v_enc.cancelled_at is not null then
    raise exception 'This visit is closed and is kept as it closed.'
      using hint = 'encounter_closed',
            detail = 'Revert the discharge, with a reason, to change it.';
  end if;

  -- Set session config for the trigger to capture in the triage_events log
  perform set_config('app.triage_reason', coalesce(p_reason, ''), true);

  update public.encounters
     set triage_level = v_parsed_level
   where id = p_encounter_id;
end;
$$;

revoke all on function public.retriage_encounter(uuid, text, text) from public, anon;
grant execute on function public.retriage_encounter(uuid, text, text) to authenticated;
