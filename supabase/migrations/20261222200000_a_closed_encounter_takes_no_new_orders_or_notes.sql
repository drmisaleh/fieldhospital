-- A closed encounter takes no new orders or notes.
--
-- Once a visit is discharged (or cancelled as opened in error) its record
-- is finished: it still took orders, plans, prescriptions, diagnoses and
-- notes, from the chart and from any RPC that writes them. Now the database
-- refuses them. A correction reopens the visit first (Revert discharge,
-- which takes close_encounter and a reason), and so leaves a trace.
--
-- What a closed visit still takes:
--   - addenda to its signed notes (add_note_addendum): the record is
--     corrected by appending to it, never by a new note;
--   - signing, cosigning and retracting its notes, and the lifecycle of
--     the orders it already holds (results, review, acknowledgement,
--     cosigning a verbal order, discontinuing): those change rows that
--     exist, and only inserts are refused here;
--   - writes with no signed-in user (seeds, maintenance), as the encounter
--     guard allows them.
--
-- execute_encounter_discharge writes its discharge summary before it closes
-- the encounter, so it is not caught by this.

create or replace function public.encounter_is_closed(p_encounter_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (select e.discharge_date_time is not null or e.cancelled_at is not null
       from public.encounters e
      where e.id = p_encounter_id),
    false);
$$;

revoke all on function public.encounter_is_closed(uuid) from public, anon;
grant execute on function public.encounter_is_closed(uuid) to authenticated;

create or replace function public.guard_closed_encounter_write()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or new.encounter_id is null then
    return new;
  end if;

  if tg_table_name = 'clinical_entries' then
    -- An addendum is how a closed record is corrected.
    if new.parent_note_id is not null then
      return new;
    end if;
    -- A draft left on the chart is not written to once the visit is closed;
    -- signing it (app.clinical_note_transition) is not writing to it.
    if tg_op = 'UPDATE'
       and (coalesce(current_setting('app.clinical_note_transition', true), '') = '1'
            or (new.payload is not distinct from old.payload
                and new.type is not distinct from old.type
                and new.narrative_provenance is not distinct from old.narrative_provenance)) then
      return new;
    end if;
  end if;

  if public.encounter_is_closed(new.encounter_id) then
    if tg_op = 'UPDATE' then
      raise exception
        'This visit is closed, so its draft notes are no longer changed. Revert the discharge to reopen it.'
        using errcode = 'check_violation';
    end if;
    raise exception
      'This visit is closed, so it takes no new %. Revert the discharge to reopen it, or write it on the patient''s current visit.',
      case tg_table_name
        when 'clinical_entries'  then 'notes'
        when 'diagnoses'         then 'diagnoses'
        when 'medication_orders' then 'prescriptions'
        else 'orders'
      end
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;

revoke all on function public.guard_closed_encounter_write() from public, anon;

drop trigger if exists actions_guard_closed_encounter on public.actions;
create trigger actions_guard_closed_encounter
  before insert on public.actions
  for each row execute function public.guard_closed_encounter_write();

drop trigger if exists plans_guard_closed_encounter on public.plans;
create trigger plans_guard_closed_encounter
  before insert on public.plans
  for each row execute function public.guard_closed_encounter_write();

drop trigger if exists medication_orders_guard_closed_encounter on public.medication_orders;
create trigger medication_orders_guard_closed_encounter
  before insert on public.medication_orders
  for each row execute function public.guard_closed_encounter_write();

drop trigger if exists diagnoses_guard_closed_encounter on public.diagnoses;
create trigger diagnoses_guard_closed_encounter
  before insert on public.diagnoses
  for each row execute function public.guard_closed_encounter_write();

drop trigger if exists clinical_entries_guard_closed_encounter on public.clinical_entries;
create trigger clinical_entries_guard_closed_encounter
  before insert or update on public.clinical_entries
  for each row execute function public.guard_closed_encounter_write();
