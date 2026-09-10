-- Migration: 20260910233000_execute_disposition_order.sql
-- Description: Let a nurse carry out a clinician's disposition order, and
-- repair the encounter transition guard that the disposition split broke.
--
-- 1. guard_encounter_transitions still read new.discharge_type and
--    old.discharge_type. 20260910223000 dropped that column, and PL/pgSQL does
--    not record column dependencies, so the drop succeeded and left a trigger
--    that raises on every insert and update of encounters by a signed-in user.
--    It now guards disposition, the column that replaced it.
--
-- 2. A nurse could not execute a disposition order, though the Execute &
--    Finalize dialog exists for them. Two things stood in the way:
--    actions_update lets nursing_care_plans update only four nursing
--    categories, so marking the order matched no row; and the guard above
--    requires close_encounter to record a discharge, which nurses deliberately
--    do not hold (20260904200000). Granting them close_encounter would let them
--    discharge any patient on their own authority. Instead,
--    execute_disposition_order lets them discharge on a clinician's order: in
--    one transaction it checks the order, marks it executed and stamps the
--    discharge, and the guard admits that one stamp.
--
--    The client does the rest of the discharge itself (follow-up encounters,
--    notes), which nurses already hold create_encounter, edit_encounter and
--    enter_progress_note for. Its final encounter update writes back the time
--    and disposition stamped here, which the guard allows because the values
--    do not change.
--
-- Deliberately NOT changed: actions_update. Adding 'disposition' to the
-- nursing categories would let a nurse rewrite any field of a disposition
-- order, including where the patient is sent. The function allows exactly one
-- transition, ordered -> executed, and only as written unless the caller holds
-- close_encounter.

-- ---------------------------------------------------------------------------
-- 1. Guard: triage and discharge transitions on encounters.
--
-- Unchanged apart from discharge_type -> disposition and the order exemption.
-- The exemption is a transaction-local setting that only
-- execute_disposition_order sets; PostgREST gives clients no way to set an
-- arbitrary app.* setting, and no other function here sets it.
-- ---------------------------------------------------------------------------
create or replace function public.guard_encounter_transitions()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_discharge_changed boolean;
  v_by_order boolean;
begin
  if auth.uid() is null then
    return new;
  end if;

  -- coalesce matters: an unset setting is null, and a null here would make
  -- the check below null, which IF reads as false - admitting every discharge.
  v_by_order :=
    coalesce(current_setting('app.discharge_order_encounter', true), '') = new.id::text;

  if tg_op = 'INSERT' then
    if new.triage_level is not null
       and not public.has_permission('triage_patient') then
      raise exception
        'Assigning a triage level requires the triage_patient permission';
    end if;

    if (new.discharge_date_time is not null or new.disposition is not null)
       and not public.has_permission('close_encounter') then
      raise exception
        'Recording a discharge requires the close_encounter permission';
    end if;

    return new;
  end if;

  if new.triage_level is distinct from old.triage_level
     and not public.has_permission('triage_patient') then
    raise exception
      'Changing the triage level requires the triage_patient permission';
  end if;

  -- Covers reopening as well as discharging: clearing a discharge is the same
  -- clinical authority as setting one.
  v_discharge_changed :=
        new.discharge_date_time is distinct from old.discharge_date_time
     or new.disposition         is distinct from old.disposition;

  if v_discharge_changed
     and not v_by_order
     and not public.has_permission('close_encounter') then
    raise exception
      'Discharging or reopening an encounter requires the close_encounter permission';
  end if;

  return new;
end;
$$;

comment on function public.guard_encounter_transitions() is
  'Requires triage_patient to change triage_level and close_encounter to change '
  'discharge fields, except for a discharge stamped by execute_disposition_order.';

-- ---------------------------------------------------------------------------
-- 2. execute_disposition_order
--
-- Who may call it: anyone who may place a plan (create_clinical_plan), carry
-- one out at the bedside (nursing_care_plans), or discharge on their own
-- authority (close_encounter). Only close_encounter may carry out a different
-- disposition from the one ordered.
--
-- executedById comes from auth.uid(), not from the client.
-- ---------------------------------------------------------------------------
create or replace function public.execute_disposition_order(
  p_action_id     uuid,
  p_disposition   public.encounter_disposition,
  p_discharged_at timestamptz default now(),
  p_checklist     jsonb default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_category  public.action_category;
  v_status    text;
  v_encounter uuid;
  v_details   jsonb;
  v_raw       text;
  v_ordered   text;
begin
  if auth.uid() is null then
    raise exception 'Executing a disposition order requires a signed-in user.'
      using errcode = '42501';
  end if;

  if not (public.has_permission('close_encounter')
          or public.has_permission('create_clinical_plan')
          or public.has_permission('nursing_care_plans')) then
    raise exception 'You do not have permission to execute disposition orders.'
      using errcode = '42501';
  end if;

  select category, status, encounter_id, details
    into v_category, v_status, v_encounter, v_details
    from public.actions
   where id = p_action_id
     for update;

  if not found then
    raise exception 'Disposition order % was not found.', p_action_id
      using errcode = 'P0002';
  end if;

  if v_category <> 'disposition' then
    raise exception 'Order % is a % order, not a disposition order.',
      p_action_id, v_category
      using errcode = '22023';
  end if;

  if v_status in ('executed', 'completed', 'cancelled', 'discontinued') then
    raise exception 'This disposition order is already %.', v_status
      using errcode = '22023';
  end if;

  -- The disposition as ordered, read the way DispositionActionOrder.fromMap
  -- reads it: the current key or the two older ones, case-insensitive, the old
  -- admission values folded into inpatientAdmission, anything else
  -- dischargeHome.
  v_raw := coalesce(
    v_details ->> 'disposition',
    v_details ->> 'dispositionType',
    v_details ->> 'dischargeType'
  );
  v_ordered := case
    when lower(v_raw) in ('proceededtoadmission', 'scheduledadmission')
      then 'inpatientAdmission'
    else coalesce(
      (select e::text
         from unnest(enum_range(null::public.encounter_disposition)) as e
        where lower(e::text) = lower(v_raw)),
      'dischargeHome')
  end;

  -- A nurse carries the order out as written. Sending the patient somewhere
  -- else is a clinical decision, so it takes the authority to discharge.
  if p_disposition::text <> v_ordered
     and not public.has_permission('close_encounter') then
    raise exception
      'This order is for %; carrying out a different disposition requires the close_encounter permission.',
      v_ordered
      using errcode = '42501';
  end if;

  update public.actions
     set status     = 'executed',
         details    = coalesce(details, '{}'::jsonb)
                      || jsonb_build_object(
                           'executedById', auth.uid()::text,
                           'executedAt',   now())
                      || case
                           when p_checklist is null
                             or jsonb_typeof(p_checklist) = 'null'
                             then '{}'::jsonb
                           else jsonb_build_object('checklistItems', p_checklist)
                         end,
         updated_at = now()
   where id = p_action_id;

  -- An internal transfer moves the patient within the hospital and leaves the
  -- encounter open, so there is no discharge to record.
  if p_disposition <> 'internalTransfer' then
    perform set_config('app.discharge_order_encounter', v_encounter::text, true);
    update public.encounters
       set discharge_date_time = coalesce(p_discharged_at, now()),
           disposition         = p_disposition,
           discharged_by_id    = auth.uid()::text
     where id = v_encounter;
    perform set_config('app.discharge_order_encounter', '', true);
  end if;
end;
$$;

comment on function public.execute_disposition_order(uuid, public.encounter_disposition, timestamptz, jsonb) is
  'Marks an open disposition order executed and, unless it is an internal '
  'transfer, records the discharge it orders - the one way a caller without '
  'close_encounter can discharge a patient.';

-- Supabase's default privileges grant execute on new public functions to anon
-- as well; the function refuses anon anyway, but it should not be reachable.
revoke execute on function public.execute_disposition_order(uuid, public.encounter_disposition, timestamptz, jsonb) from public, anon;
grant execute on function public.execute_disposition_order(uuid, public.encounter_disposition, timestamptz, jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Sanity check
--
-- Fail the migration rather than deploy a guard that still names the dropped
-- column.
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (
    select 1 from pg_proc
    where oid = 'public.guard_encounter_transitions()'::regprocedure
      and prosrc like '%discharge_type%'
  ) then
    raise exception
      'guard_encounter_transitions still references discharge_type after migration';
  end if;
end $$;
