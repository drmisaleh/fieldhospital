-- An ER visit keeps when it was triaged and when a clinician first saw it.
--
-- A visit recorded only its arrival, so the ER could not tell who was
-- still waiting for a doctor, nor say how long patients waited for triage
-- or for a doctor. Now:
--
--   triaged_at  when the visit was first given a triage level, stamped here
--               on the insert or update that sets it, and filled for
--               existing visits from their first triage event;
--   seen_at,    when a clinician first saw the patient, who and their name:
--   seen_by,    set by mark_er_seen, for whoever writes plans, once - a
--   seen_by_name second "seen" leaves the first.
--
-- These are the database's: a signed-in user's direct write to them is put
-- back as it was.

alter table public.encounters
  add column if not exists triaged_at timestamptz,
  add column if not exists seen_at timestamptz,
  add column if not exists seen_by uuid,
  add column if not exists seen_by_name text;

update public.encounters e
   set triaged_at = coalesce(
         (select min(t.recorded_at) from public.triage_events t where t.encounter_id = e.id),
         e."timestamp")
 where e.triage_level is not null
   and e.triaged_at is null;

create or replace function public.encounters_keep_er_milestones()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'UPDATE'
     and auth.uid() is not null
     and current_user in ('authenticated', 'anon') then
    new.triaged_at := old.triaged_at;
    new.seen_at := old.seen_at;
    new.seen_by := old.seen_by;
    new.seen_by_name := old.seen_by_name;
  elsif tg_op = 'INSERT'
     and auth.uid() is not null
     and current_user in ('authenticated', 'anon') then
    new.triaged_at := null;
    new.seen_at := null;
    new.seen_by := null;
    new.seen_by_name := null;
  end if;

  if new.triage_level is not null and new.triaged_at is null then
    new.triaged_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists encounters_keep_er_milestones on public.encounters;
create trigger encounters_keep_er_milestones
  before insert or update on public.encounters
  for each row execute function public.encounters_keep_er_milestones();

create or replace function public.mark_er_seen(p_encounter_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc public.encounters%rowtype;
  v_name text;
begin
  if auth.uid() is null then
    raise exception 'Sign in to record that you saw the patient.' using errcode = '42501';
  end if;
  if not public.has_permission('create_clinical_plan') then
    raise exception 'Recording that a patient was seen is for the clinician who sees them (create_clinical_plan).'
      using errcode = '42501';
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Encounter % not found', p_encounter_id;
  end if;
  if v_enc.type <> 'er' then
    raise exception 'Only an ER visit is marked seen.' using hint = 'not_er';
  end if;
  if v_enc.discharge_date_time is not null or v_enc.cancelled_at is not null then
    raise exception 'This visit is closed and is kept as it closed.'
      using hint = 'encounter_closed';
  end if;
  if v_enc.seen_at is not null then
    return;
  end if;

  select coalesce(p.name, 'Clinician') into v_name from public.profiles p where p.id = auth.uid();
  update public.encounters
     set seen_at = now(),
         seen_by = auth.uid(),
         seen_by_name = coalesce(v_name, 'Clinician')
   where id = p_encounter_id;
end;
$$;

revoke all on function public.mark_er_seen(uuid) from public, anon;
grant execute on function public.mark_er_seen(uuid) to authenticated;
