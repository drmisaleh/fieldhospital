-- Any encounter opened in error is closed with a reason, never deleted.
--
-- The patient page offered "Delete" on every encounter to anyone who could
-- create one. The row policy wanted delete_records, so for everyone else
-- the delete matched no row, raised nothing, and the app said "deleted
-- successfully" while the encounter stayed put; for those who could, it
-- took the encounter and everything hanging off it with it. A clinical
-- record opened by mistake (the wrong patient, a duplicate) is closed and
-- kept, the way an outpatient visit already is (20261124100000).
--
-- mark_encounter_opened_in_error closes any encounter: an outpatient visit
-- through set_opd_visit_state, which already holds that rule; an ER visit or
-- an admission here, on the same terms - only while nothing clinical is on
-- it, and not once it has been discharged (revert the discharge first). The
-- encounter keeps cancelled_at and cancel_reason, so it leaves the open
-- lists, frees its bed and stays in the patient's history marked as such.
-- restore_encounter_opened_in_error undoes it.

create or replace function public.encounter_holds_clinical_record(p_encounter_id uuid)
returns boolean
language sql
stable
security invoker
set search_path = public
as $$
  select exists (select 1 from public.actions a
                  where a.encounter_id = p_encounter_id
                    and a.status not in ('cancelled', 'discontinued'))
      or exists (select 1 from public.medication_orders m
                  where m.encounter_id = p_encounter_id
                    and m.status not in ('draft', 'cancelled', 'discontinued'))
      or exists (select 1 from public.medication_administration x
                  where x.encounter_id = p_encounter_id)
      or exists (select 1 from public.clinical_entries e
                  where e.encounter_id = p_encounter_id
                    and e.status = 'signed')
      or exists (select 1 from public.diagnoses d
                  where d.encounter_id = p_encounter_id)
      or exists (select 1 from public.surgery_procedures s
                  where s.encounter_id = p_encounter_id)
      or exists (select 1 from public.lab_results r
                  where r.encounter_id = p_encounter_id)
      or exists (select 1 from public.consents c
                  where c.encounter_id = p_encounter_id)
      or exists (select 1 from public.deliveries b
                  where b.encounter_id = p_encounter_id);
$$;

comment on function public.encounter_holds_clinical_record(uuid) is
  'True when an encounter holds care given: a live order or medication order, a dose given, '
  'a signed note, a diagnosis, a procedure, a result, a consent or a delivery.';

create or replace function public.mark_encounter_opened_in_error(
  p_encounter_id uuid,
  p_reason       text
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_enc public.encounters%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Closing an encounter requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('edit_encounter') then
    raise exception 'Closing an encounter requires the edit_encounter permission.'
      using errcode = '42501';
  end if;
  if nullif(trim(p_reason), '') is null then
    raise exception 'Say why the encounter was opened in error.'
      using errcode = '22023';
  end if;

  select * into v_enc from public.encounters
   where id = p_encounter_id
     for update;
  if not found then
    raise exception 'Encounter % was not found.', p_encounter_id
      using errcode = 'P0002';
  end if;

  if v_enc.type = 'opd' then
    perform public.set_opd_visit_state(p_encounter_id, 'cancelled', trim(p_reason));
    return;
  end if;

  if v_enc.cancelled_at is not null then
    raise exception 'This encounter is already marked opened in error.'
      using errcode = '22023';
  end if;
  if v_enc.discharge_date_time is not null then
    raise exception 'This encounter has been discharged; revert the discharge before closing it as opened in error.'
      using errcode = '22023';
  end if;
  if public.encounter_holds_clinical_record(p_encounter_id) then
    raise exception 'This encounter has care recorded on it (orders, a signed note, a diagnosis or a result); discharge it instead.'
      using errcode = '22023';
  end if;

  update public.encounters
     set cancelled_at  = now(),
         cancel_reason = trim(p_reason)
   where id = p_encounter_id;
end;
$$;

comment on function public.mark_encounter_opened_in_error(uuid, text) is
  'Closes an encounter opened by mistake, with a reason, while nothing clinical is on it. '
  'Outpatient visits go through set_opd_visit_state.';

create or replace function public.restore_encounter_opened_in_error(p_encounter_id uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_enc public.encounters%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Restoring an encounter requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('edit_encounter') then
    raise exception 'Restoring an encounter requires the edit_encounter permission.'
      using errcode = '42501';
  end if;

  select * into v_enc from public.encounters
   where id = p_encounter_id
     for update;
  if not found then
    raise exception 'Encounter % was not found.', p_encounter_id
      using errcode = 'P0002';
  end if;

  if v_enc.type = 'opd' then
    perform public.set_opd_visit_state(p_encounter_id, 'restore');
    return;
  end if;

  if v_enc.cancelled_at is null then
    raise exception 'This encounter is not marked opened in error.'
      using errcode = '22023';
  end if;

  update public.encounters
     set cancelled_at  = null,
         cancel_reason = null
   where id = p_encounter_id;
end;
$$;

comment on function public.restore_encounter_opened_in_error(uuid) is
  'Undoes mark_encounter_opened_in_error.';

revoke execute on function public.encounter_holds_clinical_record(uuid) from public, anon;
revoke execute on function public.mark_encounter_opened_in_error(uuid, text) from public, anon;
revoke execute on function public.restore_encounter_opened_in_error(uuid) from public, anon;
grant execute on function public.encounter_holds_clinical_record(uuid) to authenticated;
grant execute on function public.mark_encounter_opened_in_error(uuid, text) to authenticated;
grant execute on function public.restore_encounter_opened_in_error(uuid) to authenticated;
