-- A patient's home medicines are reconciled at admission and at discharge.
--
-- The history now keeps the medicines a patient takes at home
-- (patient_history_entries, section 'medications'). Nothing said what
-- became of them in hospital: whether each was carried on as an order,
-- held while in, or stopped; nor, at discharge, whether a held one was to
-- be taken again. A tablet missed for a week, or doubled because the
-- patient took their own beside the ward's, starts there.
--
-- medication_reconciliations, new: one row each time a visit's home
-- medicines were gone through, of a kind:
--
--   admission  each home medicine: continue (carried on as an order here),
--              hold (not given while in), or stop.
--   discharge  each home medicine: resume, or stop.
--
-- decisions is the list as decided: [{entryId, medicine, decision, note}].
-- Every home medicine still taken is decided; one stopped here is marked
-- stopped in the history, with why. A reconciliation is also a review of
-- the medications section, in that visit. Reminded, not held: nothing
-- waits on it (20261229100000).
--
-- DATABASE IMPACT
--   table  medication_reconciliations          new; RLS select only; realtime
--   func   record_medication_reconciliation    new; update_patient_history
--   rows   patient_history_entries             a stopped medicine goes inactive
--   rows   patient_history_reviews             a medications review per reconciliation
--   merge  patient_id with a one-column key: swept and undone with the rest.

create table if not exists public.medication_reconciliations (
  id                uuid primary key default gen_random_uuid(),
  patient_id        uuid not null references public.patients (id),
  encounter_id      uuid not null references public.encounters (id) on delete cascade,
  kind              text not null check (kind in ('admission', 'discharge')),
  decisions         jsonb not null default '[]'::jsonb check (jsonb_typeof(decisions) = 'array'),
  note              text,
  completed_by_id   uuid default auth.uid(),
  completed_by_name text,
  completed_at      timestamptz not null default now()
);

comment on table public.medication_reconciliations is
  'Each time a visit''s home medicines were reconciled, at admission or discharge, and what was decided for each.';

create index if not exists medication_reconciliations_patient_idx
  on public.medication_reconciliations (patient_id);
create index if not exists medication_reconciliations_encounter_idx
  on public.medication_reconciliations (encounter_id, kind, completed_at desc);

alter table public.medication_reconciliations enable row level security;

drop policy if exists medication_reconciliations_select on public.medication_reconciliations;
create policy medication_reconciliations_select on public.medication_reconciliations
  for select using ((select public.is_active_user()) and (select public.has_permission('view_patient_chart')));

revoke all on public.medication_reconciliations from anon;
grant select on public.medication_reconciliations to authenticated;

do $$
begin
  alter publication supabase_realtime add table public.medication_reconciliations;
exception when duplicate_object then
  null;
end $$;

create or replace function public.record_medication_reconciliation(
  p_encounter_id uuid,
  p_kind         text,
  p_decisions    jsonb,
  p_note         text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc      public.encounters;
  v_name     text := public._history_actor_name();
  v_allowed  text[];
  v_item     jsonb;
  v_entry    public.patient_history_entries;
  v_decision text;
  v_note     text;
  v_seen     uuid[] := '{}';
  v_out      jsonb := '[]'::jsonb;
  v_missing  text;
  v_id       uuid;
begin
  if not public.has_permission('update_patient_history') then
    raise exception 'Reconciling medicines needs the update_patient_history permission.' using errcode = '42501';
  end if;
  if p_kind not in ('admission', 'discharge') then
    raise exception 'A reconciliation is at admission or at discharge.' using errcode = '22023';
  end if;
  select * into v_enc from public.encounters where id = p_encounter_id;
  if not found then
    raise exception 'No visit %.', p_encounter_id using errcode = 'P0002';
  end if;
  if public.encounter_is_closed(p_encounter_id) then
    raise exception 'This visit is closed. Revert the discharge to reconcile its medicines.' using errcode = '23514';
  end if;
  if p_decisions is null or jsonb_typeof(p_decisions) <> 'array' then
    raise exception 'Give a decision for each home medicine.' using errcode = '22023';
  end if;
  v_allowed := case p_kind when 'admission' then array['continue', 'hold', 'stop']
                           else array['resume', 'stop'] end;

  for v_item in select value from jsonb_array_elements(p_decisions) loop
    v_decision := v_item ->> 'decision';
    v_note := nullif(btrim(coalesce(v_item ->> 'note', '')), '');
    if v_decision is null or not (v_decision = any (v_allowed)) then
      raise exception 'At %, a medicine is %.', p_kind, array_to_string(v_allowed, ', ') using errcode = '22023';
    end if;
    select * into v_entry from public.patient_history_entries
     where id = (v_item ->> 'entryId')::uuid
       and patient_id = v_enc.patient_id
       and section = 'medications'
       and status = 'active'
     for update;
    if not found then
      raise exception 'That home medicine is not one this patient is taking.' using errcode = '22023';
    end if;
    if v_entry.id = any (v_seen) then
      raise exception '% is decided twice.', v_entry.summary using errcode = '22023';
    end if;
    v_seen := v_seen || v_entry.id;

    if v_decision = 'stop' then
      update public.patient_history_entries
         set status          = 'inactive',
             status_reason   = 'Stopped at ' || p_kind || coalesce(': ' || v_note, ''),
             updated_by_id   = auth.uid(),
             updated_by_name = v_name,
             updated_at      = now(),
             history         = history || jsonb_build_array(jsonb_build_object(
                                 'at', now(), 'byId', auth.uid(), 'byName', v_name,
                                 'action', 'stopped', 'reason', 'Stopped at ' || p_kind || coalesce(': ' || v_note, ''),
                                 'encounterId', p_encounter_id,
                                 'before', to_jsonb(v_entry) - 'history'))
       where id = v_entry.id;
    end if;

    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'entryId', v_entry.id, 'medicine', v_entry.summary, 'decision', v_decision, 'note', v_note));
  end loop;

  -- Every home medicine still taken is decided.
  select string_agg(summary, ', ' order by summary) into v_missing
    from public.patient_history_entries
   where patient_id = v_enc.patient_id and section = 'medications' and status = 'active'
     and not (id = any (v_seen));
  if v_missing is not null then
    raise exception 'Decide each home medicine: % is not decided.', v_missing using errcode = '22023';
  end if;

  insert into public.medication_reconciliations
    (patient_id, encounter_id, kind, decisions, note, completed_by_id, completed_by_name)
  values
    (v_enc.patient_id, p_encounter_id, p_kind, v_out, nullif(btrim(coalesce(p_note, '')), ''), auth.uid(), v_name)
  returning id into v_id;

  -- Going through them with the patient reviews the section.
  insert into public.patient_history_reviews
    (patient_id, encounter_id, section, nothing_to_report, reviewed_by_id, reviewed_by_name)
  values
    (v_enc.patient_id, p_encounter_id, 'medications', jsonb_array_length(v_out) = 0, auth.uid(), v_name);

  return v_id;
end;
$$;

revoke execute on function public.record_medication_reconciliation(uuid, text, jsonb, text) from public, anon;
grant execute on function public.record_medication_reconciliation(uuid, text, jsonb, text) to authenticated;
