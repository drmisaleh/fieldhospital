-- An outpatient can be seen first, and a clinic names its rooms.
--
-- 1. Priority. The clinic queue ran by state, then arrival: a febrile child,
--    a woman in late pregnancy, a patient whose vitals came back red, waited
--    behind every routine follow-up that came before them. A visit now has
--    a priority - urgent, priority, or routine (null) - set at the desk or
--    by the nurse rooming them (set_opd_priority), and the queue takes the
--    urgent first within each state. Set only through the function, as the
--    room and the call are (set_opd_visit_state): a stale copy of the row,
--    written back by an unrelated edit, would otherwise undo it.
--
-- 2. Rooms. The room a patient waits in was free text: "Room 2" and "R2"
--    were two rooms, and nobody could see which rooms were free. A clinic
--    now lists its rooms (outpatient_clinics.rooms); the board offers them
--    when a patient is roomed and shows who is in each. A room not on the
--    list can still be typed, as before.

alter table public.encounters
  add column if not exists opd_priority text;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'encounters_opd_priority_known') then
    alter table public.encounters
      add constraint encounters_opd_priority_known
      check (opd_priority is null or opd_priority in ('urgent', 'priority'));
  end if;
end $$;

comment on column public.encounters.opd_priority is
  'An outpatient visit''s place in its clinic''s queue: urgent, priority, or null for routine. '
  'Set with set_opd_priority.';

alter table public.outpatient_clinics
  add column if not exists rooms text[] not null default '{}';

comment on column public.outpatient_clinics.rooms is
  'The rooms the clinic sees patients in, in the order the board offers them.';

-- Only set_opd_priority changes it.
create or replace function public.guard_opd_priority()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.opd_priority is distinct from old.opd_priority
     and auth.uid() is not null
     and current_user in ('authenticated', 'anon')
     and coalesce(current_setting('app.opd_priority', true), '') <> new.id::text then
    raise exception 'A visit''s priority is changed with set_opd_priority, not by editing the visit.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists encounters_guard_opd_priority on public.encounters;
create trigger encounters_guard_opd_priority
  before update of opd_priority on public.encounters
  for each row execute function public.guard_opd_priority();

create or replace function public.set_opd_priority(
  p_encounter_id uuid,
  p_priority     text
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_enc      public.encounters%rowtype;
  v_priority text := nullif(lower(trim(coalesce(p_priority, ''))), '');
begin
  if auth.uid() is null then
    raise exception 'Changing a visit requires a signed-in user.' using errcode = '42501';
  end if;
  if not public.has_permission('edit_encounter') then
    raise exception 'Changing a visit requires the edit_encounter permission.' using errcode = '42501';
  end if;
  if v_priority = 'routine' then
    v_priority := null;
  end if;
  if v_priority is not null and v_priority not in ('urgent', 'priority') then
    raise exception 'A visit is urgent, priority or routine; not %.', p_priority using errcode = '22023';
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Visit % was not found.', p_encounter_id using errcode = 'P0002';
  end if;
  if v_enc.type <> 'opd' then
    raise exception 'Only an outpatient visit has a place in a clinic queue.' using errcode = '22023';
  end if;
  if public.opd_visit_state(v_enc) not in ('booked', 'waiting', 'ready') then
    raise exception 'Only a visit still waiting to be seen is moved up or down the queue.' using errcode = '22023';
  end if;

  perform set_config('app.opd_priority', v_enc.id::text, true);
  update public.encounters set opd_priority = v_priority where id = v_enc.id;
  perform set_config('app.opd_priority', '', true);
end;
$$;

comment on function public.set_opd_priority(uuid, text) is
  'Sets an outpatient visit''s priority in its clinic''s queue: urgent, priority, or routine (null). '
  'Only while the patient is still to be seen.';

revoke execute on function public.set_opd_priority(uuid, text) from public, anon;
grant execute on function public.set_opd_priority(uuid, text) to authenticated;
