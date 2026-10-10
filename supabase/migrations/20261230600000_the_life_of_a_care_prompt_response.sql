-- Migration: 20261230600000_the_life_of_a_care_prompt_response.sql
-- Description: what may happen to a care prompt response, from the review of
-- 2026-10-10.
--
-- 1. A closed visit finishes what it owed, and takes nothing new. The
--    closed-encounter lock (20261222200000) never reached
--    checkpoint_form_responses: a prompt could be filled or a signed one
--    amended weeks after discharge. Now a discharged visit takes only the
--    prompts it owed at discharge and had not finished (a death or a patient
--    leaving against advice is not held, 20261230500000, and leaves them
--    open); such a save is marked after_close. A finished prompt is not
--    amended once the visit is closed, and a cancelled visit takes nothing.
--
-- 2. What a closed visit owes is frozen at discharge
--    (checkpoint_forms_owed_at_close). It was worked out again on every
--    read: a prompt added today was owed by every visit ever discharged, and
--    deactivating one dropped it from them all. A reverted discharge thaws
--    it. Visits already discharged are frozen as they stand now.
--
-- 3. A confidential MHPSS episode stays sealed. A prompt filed against one
--    was listed and readable by anyone with the chart, though the episode
--    itself (mhpss_episodes_select) is hidden from all but read_mhpss_note
--    and its safety contact. checkpoint_source_sealed now hides it from the
--    due list, the discharge hold, the write functions and the responses'
--    select policy.
--
-- 4. Two people saving the same prompt no longer overwrite each other: a
--    write says which version it was based on (p_based_on, the updated_at
--    it read, or null for none) and is refused when someone else saved
--    since. Two first saves at once no longer end in a raw unique violation.
--
-- 5. Amending a finished prompt says why (p_reason). Each replaced version
--    keeps the form as it was asked (form_snapshot), who entered it, its
--    status and reason, and who replaced it, when and why. Signing again
--    with nothing changed records nothing. A retired field keeps its answer
--    whatever the caller sends.
--
-- 6. A due prompt may be marked not applicable, with a reason, by anyone who
--    may fill it in (waive_checkpoint_form): status 'waived', which counts
--    as done for the discharge hold.
--
-- 7. A response filed in error is marked so, with a reason
--    (mark_checkpoint_form_response_in_error): its answers go to history,
--    status 'entered_in_error', and the prompt is owed again where it was
--    due. Allowed on a closed visit too: it corrects the record.
--
-- 8. checkpoint_forms_guard checked "has answers" under the editor's own
--    row-level security, so an administrator without the chart saw none and
--    could remove an answered field. It is now security definer, and the
--    editor asks checkpoint_form_has_responses.
--
-- 9. A datetime answer must carry its offset, as the column comment always
--    said.
--
-- DATABASE IMPACT
--   table checkpoint_form_responses   status + 'waived', 'entered_in_error';
--                                     + reason, after_close; signed_at for
--                                     signed and waived; a reason for waived
--                                     and entered_in_error
--   table checkpoint_forms_owed_at_close  new; one row per discharged visit;
--                                     RLS on, no policies (definer reads)
--   trigger encounters_freeze_checkpoint_forms_owed  AFTER UPDATE OF
--                                     discharge_date_time
--   func  checkpoint_source_sealed           new
--   func  checkpoint_forms_owed_now          new (the rules, read live)
--   func  checkpoint_forms_due_for           replaced; frozen when closed,
--                                            nothing when cancelled
--   func  checkpoint_forms_due               replaced; sealed sources hidden
--   func  checkpoint_forms_hold_discharge    replaced; waived is done,
--                                            sealed sources not held
--   func  checkpoint_response_write_check    new (internal)
--   func  checkpoint_response_version        new (internal)
--   func  save_checkpoint_form_response      old 6-argument form dropped;
--                                            + p_based_on, p_reason
--   func  waive_checkpoint_form              new
--   func  mark_checkpoint_form_response_in_error  new
--   func  checkpoint_form_has_responses      new
--   func  checkpoint_forms_guard             now security definer
--   policy checkpoint_form_responses_select  + not sealed
--   data  every discharged visit's owed prompts frozen as they stand
--   breaking  save_checkpoint_form_response's signature (the app is the only
--             caller and changes with it)

-- ---------------------------------------------------------------------------
-- 1. Responses: two more states, a reason, and when the visit was closed
-- ---------------------------------------------------------------------------
alter table public.checkpoint_form_responses
  add column if not exists reason      text,
  add column if not exists after_close boolean not null default false;

alter table public.checkpoint_form_responses
  drop constraint if exists checkpoint_form_responses_status_check;
alter table public.checkpoint_form_responses
  add constraint checkpoint_form_responses_status_check
  check (status in ('draft', 'signed', 'waived', 'entered_in_error'));

alter table public.checkpoint_form_responses
  drop constraint if exists checkpoint_form_responses_signed_has_time;
alter table public.checkpoint_form_responses
  add constraint checkpoint_form_responses_signed_has_time
  check ((status in ('signed', 'waived')) = (signed_at is not null));

alter table public.checkpoint_form_responses
  drop constraint if exists checkpoint_form_responses_reason_given;
alter table public.checkpoint_form_responses
  add constraint checkpoint_form_responses_reason_given
  check (status not in ('waived', 'entered_in_error')
         or btrim(coalesce(reason, '')) <> '');

comment on column public.checkpoint_form_responses.status is
  'draft, signed, waived (marked not applicable, with a reason; done for '
  'the discharge hold) or entered_in_error (its answers moved to history; '
  'the prompt is owed again where it was due).';
comment on column public.checkpoint_form_responses.reason is
  'Why the response is as it is: not applicable (waived), entered in error, '
  'or why a finished one was last amended.';
comment on column public.checkpoint_form_responses.after_close is
  'Last saved after the visit was discharged: a prompt it owed and had not '
  'finished, completed late.';
comment on column public.checkpoint_form_responses.history is
  'Earlier versions, oldest first: {values, form_version, form_snapshot, '
  'status, reason, entered_by_name, entered_at, signed_by, signed_by_name, '
  'signed_at, replaced_by_name, replaced_at, replaced_reason}.';

-- ---------------------------------------------------------------------------
-- 2. A confidential MHPSS episode stays sealed
-- ---------------------------------------------------------------------------
create or replace function public.checkpoint_source_sealed(
  p_source_type text,
  p_source_id   text
)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  -- The same seal as mhpss_episodes_select. Nobody signed in (a seed, a
  -- maintenance job) is not a reader it hides anything from.
  select p_source_type = 'pathway'
     and auth.uid() is not null
     and exists (
           select 1 from public.mhpss_episodes e
            where e.id::text = p_source_id
              and e.is_confidential
              -- An episode with no safety contact compares null: not theirs.
              and not (public.has_permission_strict('read_mhpss_note')
                       or coalesce(e.safety_contact_id = auth.uid(), false)));
$$;

comment on function public.checkpoint_source_sealed(text, text) is
  'Whether a care prompt''s source is a confidential MHPSS episode the '
  'caller may not read (mhpss_episodes_select''s seal).';

revoke all on function public.checkpoint_source_sealed(text, text) from public, anon;
grant execute on function public.checkpoint_source_sealed(text, text) to authenticated, service_role;

alter policy checkpoint_form_responses_select on public.checkpoint_form_responses
  using (
    (select public.is_active_user())
    and (select public.has_permission('view_patient_chart'))
    and (source_type <> 'pathway'
         or not public.checkpoint_source_sealed(source_type, source_id))
  );

-- ---------------------------------------------------------------------------
-- 3. What a visit owes: read live while it is open, frozen once discharged
-- ---------------------------------------------------------------------------
create table if not exists public.checkpoint_forms_owed_at_close (
  encounter_id uuid primary key references public.encounters (id) on delete cascade,
  owed         jsonb not null default '[]'::jsonb
               check (jsonb_typeof(owed) = 'array'),
  frozen_at    timestamptz not null default now()
);

comment on table public.checkpoint_forms_owed_at_close is
  'The care prompts a visit owed when it was discharged, as '
  'checkpoint_forms_owed_now rows. Read by checkpoint_forms_due_for; '
  'written by encounters_freeze_checkpoint_forms_owed. No policies: only '
  'definer functions read it.';

alter table public.checkpoint_forms_owed_at_close enable row level security;
revoke all on public.checkpoint_forms_owed_at_close from anon, authenticated;

drop function if exists public.checkpoint_forms_due(uuid);
drop function if exists public.checkpoint_forms_due_for(uuid);

-- The rules, read against the visit as it stands: 20261230500000's
-- checkpoint_forms_due_for without the responses.
create or replace function public.checkpoint_forms_owed_now(p_encounter_id uuid)
returns table (
  form_id                uuid,
  form_code              text,
  form_name              text,
  required_for_discharge boolean,
  suggested              boolean,
  source_type            text,
  source_id              text,
  source_label           text,
  holds_dispositions     text[]
)
language sql
stable
security definer
set search_path = public
as $$
  with enc as (
    select e.*,
           coalesce(e.discharge_date_time, now()) as window_end
      from public.encounters e
     where e.id = p_encounter_id
  ),
  rules as (
    select f.id as form_id, f.code as form_code, f.name as form_name,
           f.required_for_discharge, r.rule,
           r.rule ->> 'event' as event,
           public.checkpoint_rule_list(r.rule, 'keywords') as keywords
      from public.checkpoint_forms f
      cross join lateral jsonb_array_elements(f.triggers) as r(rule)
      cross join enc
     where f.active
       and r.rule ->> 'event' <> 'manual'
       and (cardinality(public.checkpoint_rule_list(r.rule, 'service_types')) = 0
            or lower(enc.type::text) = any (public.checkpoint_rule_list(r.rule, 'service_types')))
       and (cardinality(public.checkpoint_rule_list(r.rule, 'service_line_ids')) = 0
            or lower(enc.service_line_id::text) = any (public.checkpoint_rule_list(r.rule, 'service_line_ids')))
  ),
  hits as (
    select r.form_id, r.form_code, r.form_name, r.required_for_discharge,
           false as suggested,
           'encounter'::text as source_type, null::text as source_id,
           null::text as source_label
      from rules r cross join enc
     where (r.event = 'arrival' and not coalesce(enc.is_admission_scheduled, false))
        or (r.event = 'triage' and enc.triage_level is not null)
        or (r.event = 'admission'
            and (enc.type = 'admission'
                 or (enc.admission_date_time is not null and enc.type <> 'opd')))
        or (r.event = 'joined_service_line' and enc.service_line_id is not null)
        or (r.event = 'discharge_planned' and exists (
              select 1 from public.actions a
               where a.encounter_id = enc.id
                 and a.category = 'disposition'
                 and a.status not in ('cancelled', 'discontinued')))

    union all

    select r.form_id, r.form_code, r.form_name, r.required_for_discharge,
           cardinality(r.keywords) > 0, 'action', a.id::text, a.title
      from rules r
      join public.actions a
        on a.encounter_id = p_encounter_id
       and a.category = 'surgery'
       and a.status = 'completed'
     where r.event = 'operation_signed'
       and (cardinality(public.checkpoint_rule_list(r.rule, 'specialties')) = 0
            or exists (
              select 1 from public.surgery_procedures sp
               where sp.surgery_id = a.id
                 and lower(btrim(sp.specialty)) = any (public.checkpoint_rule_list(r.rule, 'specialties'))))
       and (cardinality(public.checkpoint_rule_list(r.rule, 'regions')) = 0
            or exists (
              select 1 from public.surgery_procedures sp
               where sp.surgery_id = a.id
                 and lower(sp.anatomical_region) = any (public.checkpoint_rule_list(r.rule, 'regions'))))
       and (cardinality(r.keywords) = 0
            or exists (
              select 1
                from unnest(r.keywords) kw
               where position(kw in lower(coalesce(a.title, ''))) > 0
                  or position(kw in lower(coalesce(a.details ->> 'procedureName', ''))) > 0
                  or exists (
                    select 1 from public.surgery_procedures sp
                     where sp.surgery_id = a.id
                       and position(kw in lower(sp.procedure_name)) > 0)))

    union all

    select r.form_id, r.form_code, r.form_name, r.required_for_discharge,
           cardinality(r.keywords) > 0, 'action', a.id::text, a.title
      from rules r
      join public.actions a on a.encounter_id = p_encounter_id
     where r.event in ('action_ordered', 'action_completed')
       and (cardinality(public.checkpoint_rule_list(r.rule, 'action_categories')) = 0
            or lower(a.category::text) = any (public.checkpoint_rule_list(r.rule, 'action_categories')))
       and case r.event
             when 'action_completed' then a.status in ('completed', 'executed')
             else a.status not in ('cancelled', 'discontinued', 'withdrawn', 'rejected')
           end
       and (cardinality(r.keywords) = 0
            or exists (
              select 1 from unnest(r.keywords) kw
               where position(kw in lower(coalesce(a.title, ''))) > 0))

    union all

    select r.form_id, r.form_code, r.form_name, r.required_for_discharge,
           false, 'pathway', p.id::text, p.label
      from rules r
      join (
        select 'stoma' as kind, s.id, 'Stoma pathway' as label
          from public.stoma_pathways s where s.creation_encounter_id = p_encounter_id
        union all
        select 'stump', s.id, 'Stump pathway'
          from public.stump_pathways s where s.amputation_encounter_id = p_encounter_id
        union all
        select 'physiotherapy', e.id, 'Physiotherapy episode'
          from public.physio_episodes e where e.opened_encounter_id = p_encounter_id
        union all
        select 'mhpss', e.id, 'MHPSS episode'
          from public.mhpss_episodes e where e.opened_encounter_id = p_encounter_id
        union all
        select 'fracture', f.id,
               concat_ws(' ',
                 case when f.side <> 'na' then initcap(f.side) end,
                 f.bone, 'fracture')
          from public.fractures f where f.encounter_id = p_encounter_id
        union all
        select 'pregnancy', pg.id, 'Pregnancy'
          from public.pregnancies pg, enc
         where pg.patient_id = enc.patient_id
           and pg.created_at between enc."timestamp" and enc.window_end
      ) p on true
     where r.event = 'pathway_started'
       and (cardinality(public.checkpoint_rule_list(r.rule, 'pathway_kinds')) = 0
            or p.kind = any (public.checkpoint_rule_list(r.rule, 'pathway_kinds')))
  ),
  owed as (
    select h.form_id, h.form_code, h.form_name, h.required_for_discharge,
           bool_and(h.suggested) as suggested,
           h.source_type, h.source_id, min(h.source_label) as source_label
      from hits h
     group by h.form_id, h.form_code, h.form_name, h.required_for_discharge,
              h.source_type, h.source_id
  )
  select o.form_id, o.form_code, o.form_name, o.required_for_discharge,
         o.suggested, o.source_type, o.source_id, o.source_label,
         f.holds_dispositions::text[]
    from owed o
    join public.checkpoint_forms f on f.id = o.form_id;
$$;

comment on function public.checkpoint_forms_owed_now(uuid) is
  'The care prompts a visit owes by the rules as they stand now, without '
  'the responses. checkpoint_forms_due_for reads it while the visit is '
  'open; the freeze reads it at discharge.';

revoke execute on function public.checkpoint_forms_owed_now(uuid) from public, anon, authenticated;
grant execute on function public.checkpoint_forms_owed_now(uuid) to service_role;

create function public.checkpoint_forms_due_for(p_encounter_id uuid)
returns table (
  form_id                uuid,
  form_code              text,
  form_name              text,
  required_for_discharge boolean,
  suggested              boolean,
  source_type            text,
  source_id              text,
  source_label           text,
  response_id            uuid,
  response_status        text,
  holds_dispositions     text[]
)
language sql
stable
security definer
set search_path = public
as $$
  with enc as (
    select e.id, e.discharge_date_time, e.cancelled_at
      from public.encounters e
     where e.id = p_encounter_id
  ),
  frozen as (
    select c.owed from public.checkpoint_forms_owed_at_close c
     where c.encounter_id = p_encounter_id
  ),
  owed as (
    -- Open, or discharged before anything was frozen: the rules now.
    select n.*
      from enc, public.checkpoint_forms_owed_now(p_encounter_id) n
     where enc.cancelled_at is null
       and (enc.discharge_date_time is null or not exists (select 1 from frozen))
    union all
    -- Discharged: what it owed then.
    select x.form_id, x.form_code, x.form_name, x.required_for_discharge,
           x.suggested, x.source_type, x.source_id, x.source_label,
           x.holds_dispositions
      from enc, frozen,
           jsonb_to_recordset(frozen.owed) as x(
             form_id uuid, form_code text, form_name text,
             required_for_discharge boolean, suggested boolean,
             source_type text, source_id text, source_label text,
             holds_dispositions text[])
     where enc.cancelled_at is null
       and enc.discharge_date_time is not null
  )
  select o.form_id, o.form_code, o.form_name, o.required_for_discharge,
         o.suggested, o.source_type, o.source_id, o.source_label,
         resp.id, resp.status, o.holds_dispositions
    from owed o
    left join public.checkpoint_form_responses resp
      on resp.form_id = o.form_id
     and resp.encounter_id = p_encounter_id
     and resp.source_type = o.source_type
     and coalesce(resp.source_id, '') = coalesce(o.source_id, '')
   order by o.required_for_discharge desc, o.suggested, o.form_name, o.source_label;
$$;

comment on function public.checkpoint_forms_due_for(uuid) is
  'The care prompts a visit owes, one row per form and source, with the '
  'response so far: by the rules while it is open, as frozen once '
  'discharged, none once cancelled. No caller check: the hold calls it. '
  'Clients call checkpoint_forms_due.';

revoke execute on function public.checkpoint_forms_due_for(uuid) from public, anon, authenticated;
grant execute on function public.checkpoint_forms_due_for(uuid) to service_role;

create function public.checkpoint_forms_due(p_encounter_id uuid)
returns table (
  form_id                uuid,
  form_code              text,
  form_name              text,
  required_for_discharge boolean,
  suggested              boolean,
  source_type            text,
  source_id              text,
  source_label           text,
  response_id            uuid,
  response_status        text,
  holds_dispositions     text[]
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not (public.is_active_user() and public.has_permission('view_patient_chart')) then
    raise exception 'You do not have permission to read this chart.'
      using errcode = '42501';
  end if;
  return query
    select d.* from public.checkpoint_forms_due_for(p_encounter_id) d
     where not public.checkpoint_source_sealed(d.source_type, d.source_id);
end;
$$;

comment on function public.checkpoint_forms_due(uuid) is
  'The care prompts a visit owes, for the chart, without a confidential '
  'episode the reader may not see. Needs view_patient_chart.';

revoke execute on function public.checkpoint_forms_due(uuid) from public, anon;
grant execute on function public.checkpoint_forms_due(uuid) to authenticated, service_role;

-- Frozen at discharge, thawed when a discharge is reverted.
create or replace function public.freeze_checkpoint_forms_owed()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if old.discharge_date_time is null and new.discharge_date_time is not null then
    insert into public.checkpoint_forms_owed_at_close (encounter_id, owed, frozen_at)
    values (
      new.id,
      coalesce((select jsonb_agg(to_jsonb(n))
                  from public.checkpoint_forms_owed_now(new.id) n), '[]'::jsonb),
      now())
    on conflict (encounter_id) do update
      set owed = excluded.owed, frozen_at = excluded.frozen_at;
  elsif old.discharge_date_time is not null and new.discharge_date_time is null then
    delete from public.checkpoint_forms_owed_at_close where encounter_id = new.id;
  end if;
  return null;
end;
$$;

comment on function public.freeze_checkpoint_forms_owed() is
  'Keeps what a visit owed at discharge in checkpoint_forms_owed_at_close, '
  'and lets it go when the discharge is reverted.';

revoke all on function public.freeze_checkpoint_forms_owed() from public, anon;

drop trigger if exists encounters_freeze_checkpoint_forms_owed on public.encounters;
create trigger encounters_freeze_checkpoint_forms_owed
  after update of discharge_date_time on public.encounters
  for each row execute function public.freeze_checkpoint_forms_owed();

-- Visits already discharged owe what the rules say of them now.
insert into public.checkpoint_forms_owed_at_close (encounter_id, owed, frozen_at)
select e.id,
       coalesce((select jsonb_agg(to_jsonb(n))
                   from public.checkpoint_forms_owed_now(e.id) n), '[]'::jsonb),
       now()
  from public.encounters e
 where e.discharge_date_time is not null
   and e.cancelled_at is null
on conflict (encounter_id) do nothing;

-- ---------------------------------------------------------------------------
-- 4. The hold: waived is done, and a sealed episode holds nothing
-- ---------------------------------------------------------------------------
create or replace function public.checkpoint_forms_hold_discharge()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_missing text;
begin
  if auth.uid() is null then
    return new;
  end if;
  if old.discharge_date_time is not null or new.discharge_date_time is null then
    return new;
  end if;

  select string_agg(d.form_name
                    || coalesce(' (' || d.source_label || ')', ''),
                    ', ' order by d.form_name, d.source_label)
    into v_missing
    from public.checkpoint_forms_due_for(new.id) d
   where d.required_for_discharge
     and not d.suggested
     and d.response_status is distinct from 'signed'
     and d.response_status is distinct from 'waived'
     and (new.disposition is null
          or new.disposition::text = any (d.holds_dispositions))
     and not public.checkpoint_source_sealed(d.source_type, d.source_id);

  if v_missing is not null then
    raise exception 'Sign the required care prompts first: %.', v_missing
      using errcode = '22023';
  end if;
  return new;
end;
$$;

comment on function public.checkpoint_forms_hold_discharge() is
  'Refuses to set encounters.discharge_date_time while a due care prompt '
  'that holds the new disposition is neither signed nor marked not '
  'applicable. A death or leaving against advice is never held.';

revoke execute on function public.checkpoint_forms_hold_discharge() from public, anon;

-- ---------------------------------------------------------------------------
-- 5. Where a response may be written, and on what it was based
-- ---------------------------------------------------------------------------

-- The checks every write to a response makes: the caller, the visit, the
-- source, and the version read. Returns the patient. p_finishing is true for
-- a save or a waiver (only what a closed visit still owes), false for
-- marking one in error (a correction, allowed on a closed visit).
create or replace function public.checkpoint_response_write_check(
  p_form_id      uuid,
  p_encounter_id uuid,
  p_source_type  text,
  p_source_id    text,
  p_existing     public.checkpoint_form_responses,
  p_based_on     timestamptz,
  p_finishing    boolean
)
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_enc public.encounters%rowtype;
begin
  if not public.has_permission('edit_encounter') then
    raise exception 'You do not have permission to fill in care prompts.'
      using errcode = '42501';
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id;
  if v_enc.id is null then
    raise exception 'The encounter was not found.' using errcode = 'P0002';
  end if;

  if public.checkpoint_source_sealed(p_source_type, p_source_id) then
    raise exception 'That pathway is not this patient''s.' using errcode = 'P0002';
  end if;

  if v_enc.cancelled_at is not null then
    raise exception 'This visit was cancelled, so it takes no care prompts.'
      using errcode = 'check_violation';
  end if;

  if p_finishing and v_enc.discharge_date_time is not null then
    if p_existing.status in ('signed', 'waived') then
      raise exception
        'This visit is closed, so a finished care prompt is not changed. Revert the discharge to reopen it, or mark it entered in error.'
        using errcode = 'check_violation';
    end if;
    if not exists (
      select 1 from public.checkpoint_forms_due_for(p_encounter_id) d
       where d.form_id = p_form_id
         and d.source_type = p_source_type
         and coalesce(d.source_id, '') = coalesce(p_source_id, '')
    ) then
      raise exception
        'This visit is closed, so it takes no new care prompts. Revert the discharge to reopen it.'
        using errcode = 'check_violation';
    end if;
  end if;

  -- Someone else saved since this caller read it (or saved it for the first
  -- time while this caller had it open). Web clients keep milliseconds.
  if p_existing.id is not null
     and (p_based_on is null
          or abs(extract(epoch from p_existing.updated_at - p_based_on)) >= 0.001) then
    raise exception
      'Someone else saved this care prompt since you opened it. Close it and open it again to see their answers.'
      using errcode = '40001';
  end if;

  return v_enc.patient_id;
end;
$$;

comment on function public.checkpoint_response_write_check(uuid, uuid, text, text, public.checkpoint_form_responses, timestamptz, boolean) is
  'The checks every care prompt write makes. Called by the save, waive and '
  'in-error functions only.';

revoke all on function public.checkpoint_response_write_check(uuid, uuid, text, text, public.checkpoint_form_responses, timestamptz, boolean) from public, anon, authenticated;

-- One earlier version, as history keeps it.
create or replace function public.checkpoint_response_version(
  p_row      public.checkpoint_form_responses,
  p_by_name  text,
  p_reason   text
)
returns jsonb
language sql
stable
set search_path = public
as $$
  select jsonb_build_object(
    'values',           p_row."values",
    'form_version',     p_row.form_version,
    'form_snapshot',    p_row.form_snapshot,
    'status',           p_row.status,
    'reason',           p_row.reason,
    'entered_by_name',  p_row.entered_by_name,
    'entered_at',       p_row.entered_at,
    'signed_by',        p_row.signed_by,
    'signed_by_name',   p_row.signed_by_name,
    'signed_at',        p_row.signed_at,
    'replaced_by_name', p_by_name,
    'replaced_at',      now(),
    'replaced_reason',  p_reason);
$$;

revoke all on function public.checkpoint_response_version(public.checkpoint_form_responses, text, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. Saving a response
-- ---------------------------------------------------------------------------
drop function if exists public.save_checkpoint_form_response(uuid, uuid, jsonb, boolean, text, text);

create or replace function public.save_checkpoint_form_response(
  p_form_id      uuid,
  p_encounter_id uuid,
  p_values       jsonb,
  p_sign         boolean default false,
  p_source_type  text default 'encounter',
  p_source_id    text default null,
  p_based_on     timestamptz default null,
  p_reason       text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       uuid := auth.uid();
  v_sign      boolean := coalesce(p_sign, false);
  v_reason    text := nullif(btrim(coalesce(p_reason, '')), '');
  v_form      public.checkpoint_forms%rowtype;
  v_patient   uuid;
  v_existing  public.checkpoint_form_responses%rowtype;
  v_source    text := coalesce(nullif(btrim(p_source_type), ''), 'encounter');
  v_source_id text := nullif(btrim(coalesce(p_source_id, '')), '');
  v_values    jsonb := coalesce(p_values, '{}'::jsonb);
  v_name      text;
  v_clean     jsonb := '{}'::jsonb;
  v_field     jsonb;
  v_key       text;
  v_type      text;
  v_label     text;
  v_value     jsonb;
  v_prior     jsonb;
  v_text      text;
  v_num       numeric;
  v_when      timestamptz;
  v_day       date;
  v_item      jsonb;
  v_seen      text[];
  v_id        uuid;
  v_closed    boolean;
  v_finished  boolean;
begin
  select * into v_form from public.checkpoint_forms where id = p_form_id;
  if not found then
    raise exception 'The form was not found.' using errcode = 'P0002';
  end if;

  if v_source not in ('encounter', 'action', 'pathway') then
    raise exception '"%" is not something a form can be filled for.', v_source
      using errcode = '22023';
  end if;
  if v_source = 'encounter' then
    v_source_id := null;
  elsif v_source_id is null then
    raise exception 'Say which % the form is for.', v_source using errcode = '22023';
  end if;

  select * into v_existing
    from public.checkpoint_form_responses
   where form_id = p_form_id
     and encounter_id = p_encounter_id
     and source_type = v_source
     and coalesce(source_id, '') = coalesce(v_source_id, '')
   for update;

  v_patient := public.checkpoint_response_write_check(
    p_form_id, p_encounter_id, v_source, v_source_id, v_existing, p_based_on, true);

  if v_source = 'action' and not exists (
    select 1 from public.actions
     where id::text = v_source_id and encounter_id = p_encounter_id
  ) then
    raise exception 'That order is not on this encounter.' using errcode = 'P0002';
  elsif v_source = 'pathway' and not exists (
    select 1 from public.stoma_pathways  where id::text = v_source_id and patient_id = v_patient
    union all
    select 1 from public.stump_pathways  where id::text = v_source_id and patient_id = v_patient
    union all
    select 1 from public.pregnancies     where id::text = v_source_id and patient_id = v_patient
    union all
    select 1 from public.physio_episodes where id::text = v_source_id and patient_id = v_patient
    union all
    select 1 from public.mhpss_episodes  where id::text = v_source_id and patient_id = v_patient
    union all
    select 1 from public.fractures       where id::text = v_source_id and patient_id = v_patient
  ) then
    raise exception 'That pathway is not this patient''s.' using errcode = 'P0002';
  end if;

  v_finished := coalesce(v_existing.status in ('signed', 'waived'), false);
  if (v_existing.id is null or v_existing.status = 'entered_in_error')
     and not v_form.active then
    raise exception 'The form "%" is no longer in use.', v_form.name
      using errcode = '22023';
  end if;
  if v_finished and not v_sign then
    raise exception 'A finished care prompt is amended and signed again, not saved as a draft.'
      using errcode = '22023';
  end if;
  if v_finished and v_reason is null then
    raise exception 'Say why the care prompt is amended.' using errcode = '22023';
  end if;

  if jsonb_typeof(v_values) is distinct from 'object' then
    raise exception 'The answers must be an object keyed by field.' using errcode = '22023';
  end if;
  for v_key in select jsonb_object_keys(v_values) loop
    if not exists (
      select 1 from jsonb_array_elements(v_form.fields) f where f ->> 'key' = v_key
    ) then
      raise exception 'The form "%" has no field "%".', v_form.name, v_key
        using errcode = '22023';
    end if;
  end loop;

  -- Each value against its field. A blank value is no value. A response
  -- marked in error starts again from nothing.
  for v_field in select * from jsonb_array_elements(v_form.fields) loop
    v_key   := v_field ->> 'key';
    v_type  := v_field ->> 'type';
    v_label := v_field ->> 'label';
    v_value := v_values -> v_key;
    v_prior := case when v_existing.status = 'entered_in_error' then null
                    else v_existing."values" -> v_key end;

    -- A retired field keeps the answer it already had, and takes no new one,
    -- whatever the caller sends.
    if coalesce((v_field ->> 'retired')::boolean, false) then
      if v_prior is not null then
        v_clean := v_clean || jsonb_build_object(v_key, v_prior);
      end if;
      continue;
    end if;

    if v_value is not null and (
         jsonb_typeof(v_value) = 'null'
         or (jsonb_typeof(v_value) = 'string' and btrim(v_value #>> '{}') = '')
         or (jsonb_typeof(v_value) = 'array' and jsonb_array_length(v_value) = 0)
       ) then
      v_value := null;
    end if;

    if v_value is null then
      if v_sign and coalesce((v_field ->> 'required')::boolean, false) then
        raise exception '"%" is required.', v_label using errcode = '22023';
      end if;
      continue;
    end if;

    case v_type
      when 'text', 'long_text' then
        if jsonb_typeof(v_value) <> 'string' then
          raise exception '"%" must be text.', v_label using errcode = '22023';
        end if;
        v_value := to_jsonb(btrim(v_value #>> '{}'));

      when 'number', 'integer' then
        if jsonb_typeof(v_value) <> 'number' then
          raise exception '"%" must be a number.', v_label using errcode = '22023';
        end if;
        v_num := (v_value #>> '{}')::numeric;
        if v_type = 'integer' and v_num <> trunc(v_num) then
          raise exception '"%" must be a whole number.', v_label using errcode = '22023';
        end if;
        if jsonb_typeof(v_field -> 'min') = 'number'
           and v_num < (v_field ->> 'min')::numeric then
          raise exception '"%" cannot be below %.', v_label, v_field ->> 'min'
            using errcode = '22023';
        end if;
        if jsonb_typeof(v_field -> 'max') = 'number'
           and v_num > (v_field ->> 'max')::numeric then
          raise exception '"%" cannot be above %.', v_label, v_field ->> 'max'
            using errcode = '22023';
        end if;

      when 'date' then
        v_text := v_value #>> '{}';
        if jsonb_typeof(v_value) <> 'string' or v_text !~ '^\d{4}-\d{2}-\d{2}$' then
          raise exception '"%" must be a date (YYYY-MM-DD).', v_label using errcode = '22023';
        end if;
        begin
          v_day := v_text::date;
        exception when others then
          raise exception '"%" is not a real date.', v_label using errcode = '22023';
        end;
        -- A day of grace: the clinician's today may be the server's tomorrow.
        if not coalesce((v_field ->> 'allow_future')::boolean, false)
           and v_day > (now() + interval '1 day')::date then
          raise exception '"%" cannot be in the future.', v_label using errcode = '22023';
        end if;

      when 'datetime' then
        v_text := v_value #>> '{}';
        -- With its offset: read without one, it would be the server's zone.
        if jsonb_typeof(v_value) <> 'string'
           or v_text !~ '^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}.*(Z|[+-]\d{2}(:?\d{2})?)$' then
          raise exception '"%" must be a date and time with its offset.', v_label
            using errcode = '22023';
        end if;
        begin
          v_when := v_text::timestamptz;
        exception when others then
          raise exception '"%" is not a real date and time.', v_label using errcode = '22023';
        end;
        if not coalesce((v_field ->> 'allow_future')::boolean, false)
           and v_when > now() + interval '5 minutes' then
          raise exception '"%" cannot be in the future.', v_label using errcode = '22023';
        end if;
        v_value := to_jsonb(v_when);

      when 'yes_no' then
        if jsonb_typeof(v_value) <> 'boolean' then
          raise exception '"%" must be yes or no.', v_label using errcode = '22023';
        end if;

      when 'single_choice', 'multi_choice' then
        if v_type = 'single_choice' and jsonb_typeof(v_value) <> 'string' then
          raise exception '"%" takes one of its options.', v_label using errcode = '22023';
        end if;
        if v_type = 'multi_choice' and jsonb_typeof(v_value) <> 'array' then
          raise exception '"%" takes a list of its options.', v_label using errcode = '22023';
        end if;
        v_seen := '{}';
        for v_item in
          select * from jsonb_array_elements(
            case when v_type = 'single_choice' then jsonb_build_array(v_value) else v_value end
          )
        loop
          if jsonb_typeof(v_item) <> 'string' then
            raise exception '"%" takes the codes of its options.', v_label using errcode = '22023';
          end if;
          v_text := v_item #>> '{}';
          if v_text = any (v_seen) then
            raise exception '"%" lists an option twice.', v_label using errcode = '22023';
          end if;
          v_seen := v_seen || v_text;
          -- A live option, or a retired one this response already held.
          if not exists (
            select 1 from jsonb_array_elements(v_field -> 'options') o
             where o ->> 'code' = v_text
               and (
                 not coalesce((o ->> 'retired')::boolean, false)
                 or v_prior = to_jsonb(v_text)
                 or (jsonb_typeof(v_prior) = 'array' and v_prior ? v_text)
               )
          ) then
            raise exception '"%" is not an option of "%".', v_text, v_label
              using errcode = '22023';
          end if;
        end loop;

      else
        raise exception 'The field "%" has an unknown type.', v_label using errcode = '22023';
    end case;

    v_clean := v_clean || jsonb_build_object(v_key, v_value);
  end loop;

  select name into v_name from public.profiles where id = v_uid;
  v_closed := public.encounter_is_closed(p_encounter_id);

  if v_existing.id is null then
    insert into public.checkpoint_form_responses
      (form_id, form_version, encounter_id, patient_id, source_type, source_id,
       "values", form_snapshot, status, entered_by, entered_by_name, entered_at,
       signed_by, signed_by_name, signed_at, after_close)
    values
      (v_form.id, v_form.version, p_encounter_id, v_patient, v_source, v_source_id,
       v_clean,
       jsonb_build_object('name', v_form.name, 'fields', v_form.fields),
       case when v_sign then 'signed' else 'draft' end,
       v_uid, v_name, now(),
       case when v_sign then v_uid end,
       case when v_sign then v_name end,
       case when v_sign then now() end,
       v_closed)
    on conflict do nothing
    returning id into v_id;
    -- Another first save got there between this one's read and its insert.
    if v_id is null then
      raise exception
        'Someone else saved this care prompt since you opened it. Close it and open it again to see their answers.'
        using errcode = '40001';
    end if;
    return v_id;
  end if;

  -- Signed again with nothing changed: nothing to record.
  if v_existing.status = 'signed' and v_sign
     and v_existing."values" = v_clean
     and v_existing.form_version = v_form.version then
    return v_existing.id;
  end if;

  update public.checkpoint_form_responses
     set form_version    = v_form.version,
         "values"        = v_clean,
         form_snapshot   = jsonb_build_object('name', v_form.name, 'fields', v_form.fields),
         status          = case when v_sign then 'signed' else 'draft' end,
         reason          = case when v_finished then v_reason end,
         entered_by      = v_uid,
         entered_by_name = v_name,
         entered_at      = now(),
         signed_by       = case when v_sign then v_uid end,
         signed_by_name  = case when v_sign then v_name end,
         signed_at       = case when v_sign then now() end,
         after_close     = v_closed,
         amended_at      = case when v_finished then now() else amended_at end,
         history         = case
                             when v_finished then history || jsonb_build_array(
                               public.checkpoint_response_version(v_existing, v_name, v_reason))
                             else history
                           end,
         updated_at      = now()
   where id = v_existing.id;
  return v_existing.id;
end;
$$;

comment on function public.save_checkpoint_form_response(uuid, uuid, jsonb, boolean, text, text, timestamptz, text) is
  'Saves or signs one care prompt response, checking every value against '
  'its field. p_based_on is the updated_at the caller read (null for none); '
  'a save based on an older version is refused. Signing a finished response '
  'again is an amendment and needs p_reason; the earlier version moves into '
  'history. A closed visit takes only what it still owed. Needs '
  'edit_encounter.';

revoke execute on function public.save_checkpoint_form_response(uuid, uuid, jsonb, boolean, text, text, timestamptz, text) from public, anon;
grant execute on function public.save_checkpoint_form_response(uuid, uuid, jsonb, boolean, text, text, timestamptz, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 7. Not applicable
-- ---------------------------------------------------------------------------
create or replace function public.waive_checkpoint_form(
  p_form_id      uuid,
  p_encounter_id uuid,
  p_reason       text,
  p_source_type  text default 'encounter',
  p_source_id    text default null,
  p_based_on     timestamptz default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       uuid := auth.uid();
  v_reason    text := nullif(btrim(coalesce(p_reason, '')), '');
  v_source    text := coalesce(nullif(btrim(p_source_type), ''), 'encounter');
  v_source_id text := nullif(btrim(coalesce(p_source_id, '')), '');
  v_form      public.checkpoint_forms%rowtype;
  v_existing  public.checkpoint_form_responses%rowtype;
  v_patient   uuid;
  v_name      text;
  v_id        uuid;
begin
  if v_source = 'encounter' then
    v_source_id := null;
  end if;
  select * into v_form from public.checkpoint_forms where id = p_form_id;
  if not found then
    raise exception 'The form was not found.' using errcode = 'P0002';
  end if;

  select * into v_existing
    from public.checkpoint_form_responses
   where form_id = p_form_id
     and encounter_id = p_encounter_id
     and source_type = v_source
     and coalesce(source_id, '') = coalesce(v_source_id, '')
   for update;

  v_patient := public.checkpoint_response_write_check(
    p_form_id, p_encounter_id, v_source, v_source_id, v_existing, p_based_on, true);

  if v_reason is null then
    raise exception 'Say why the care prompt does not apply.' using errcode = '22023';
  end if;
  if v_existing.status = 'signed' then
    raise exception 'A signed care prompt is amended or marked entered in error, not marked not applicable.'
      using errcode = '22023';
  end if;
  if v_existing.status = 'waived' then
    raise exception 'This care prompt is already marked not applicable.' using errcode = '22023';
  end if;
  -- Only what is owed; a prompt started by hand is simply not started.
  if not exists (
    select 1 from public.checkpoint_forms_due_for(p_encounter_id) d
     where d.form_id = p_form_id
       and d.source_type = v_source
       and coalesce(d.source_id, '') = coalesce(v_source_id, '')
  ) then
    raise exception 'Only a care prompt that is due is marked not applicable.'
      using errcode = '22023';
  end if;

  select name into v_name from public.profiles where id = v_uid;

  if v_existing.id is null then
    insert into public.checkpoint_form_responses
      (form_id, form_version, encounter_id, patient_id, source_type, source_id,
       "values", form_snapshot, status, reason, entered_by, entered_by_name,
       entered_at, signed_by, signed_by_name, signed_at, after_close)
    values
      (v_form.id, v_form.version, p_encounter_id, v_patient, v_source, v_source_id,
       '{}'::jsonb,
       jsonb_build_object('name', v_form.name, 'fields', v_form.fields),
       'waived', v_reason, v_uid, v_name, now(), v_uid, v_name, now(),
       public.encounter_is_closed(p_encounter_id))
    on conflict do nothing
    returning id into v_id;
    if v_id is null then
      raise exception
        'Someone else saved this care prompt since you opened it. Close it and open it again to see their answers.'
        using errcode = '40001';
    end if;
    return v_id;
  end if;

  -- A draft's answers are set aside: the prompt does not apply.
  update public.checkpoint_form_responses
     set "values"        = '{}'::jsonb,
         form_version    = v_form.version,
         form_snapshot   = jsonb_build_object('name', v_form.name, 'fields', v_form.fields),
         status          = 'waived',
         reason          = v_reason,
         entered_by      = v_uid,
         entered_by_name = v_name,
         entered_at      = now(),
         signed_by       = v_uid,
         signed_by_name  = v_name,
         signed_at       = now(),
         after_close     = public.encounter_is_closed(p_encounter_id),
         updated_at      = now()
   where id = v_existing.id;
  return v_existing.id;
end;
$$;

comment on function public.waive_checkpoint_form(uuid, uuid, text, text, text, timestamptz) is
  'Marks a due care prompt not applicable, with a reason; it then counts as '
  'done for the discharge hold. Signing it later is an amendment. Needs '
  'edit_encounter.';

revoke execute on function public.waive_checkpoint_form(uuid, uuid, text, text, text, timestamptz) from public, anon;
grant execute on function public.waive_checkpoint_form(uuid, uuid, text, text, text, timestamptz) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 8. Entered in error
-- ---------------------------------------------------------------------------
create or replace function public.mark_checkpoint_form_response_in_error(
  p_response_id uuid,
  p_reason      text,
  p_based_on    timestamptz default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid      uuid := auth.uid();
  v_reason   text := nullif(btrim(coalesce(p_reason, '')), '');
  v_existing public.checkpoint_form_responses%rowtype;
  v_name     text;
begin
  select * into v_existing
    from public.checkpoint_form_responses
   where id = p_response_id
   for update;
  if v_existing.id is null then
    raise exception 'The care prompt was not found.' using errcode = 'P0002';
  end if;

  perform public.checkpoint_response_write_check(
    v_existing.form_id, v_existing.encounter_id, v_existing.source_type,
    v_existing.source_id, v_existing, p_based_on, false);

  if v_reason is null then
    raise exception 'Say why the care prompt was entered in error.' using errcode = '22023';
  end if;
  if v_existing.status = 'entered_in_error' then
    raise exception 'This care prompt is already marked entered in error.' using errcode = '22023';
  end if;

  select name into v_name from public.profiles where id = v_uid;

  update public.checkpoint_form_responses
     set history         = history || jsonb_build_array(
                             public.checkpoint_response_version(v_existing, v_name, v_reason)),
         "values"        = '{}'::jsonb,
         status          = 'entered_in_error',
         reason          = v_reason,
         entered_by      = v_uid,
         entered_by_name = v_name,
         entered_at      = now(),
         signed_by       = null,
         signed_by_name  = null,
         signed_at       = null,
         updated_at      = now()
   where id = v_existing.id;
end;
$$;

comment on function public.mark_checkpoint_form_response_in_error(uuid, text, timestamptz) is
  'Marks a care prompt response entered in error, with a reason: its '
  'answers move to history and, where it is due, it is owed again. Allowed '
  'on a closed visit. Needs edit_encounter.';

revoke execute on function public.mark_checkpoint_form_response_in_error(uuid, text, timestamptz) from public, anon;
grant execute on function public.mark_checkpoint_form_response_in_error(uuid, text, timestamptz) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 9. The catalogue guard sees every answer
-- ---------------------------------------------------------------------------
alter function public.checkpoint_forms_guard() security definer;
revoke all on function public.checkpoint_forms_guard() from public, anon;

create or replace function public.checkpoint_form_has_responses(p_form_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.has_permission('manage_checkpoint_forms') then
    raise exception 'You do not have permission to build care prompts.'
      using errcode = '42501';
  end if;
  return exists (
    select 1 from public.checkpoint_form_responses where form_id = p_form_id);
end;
$$;

comment on function public.checkpoint_form_has_responses(uuid) is
  'Whether any response is filed under form p_form_id, whoever may read it: '
  'the editor retires an answered field instead of removing it. Needs '
  'manage_checkpoint_forms.';

revoke execute on function public.checkpoint_form_has_responses(uuid) from public, anon;
grant execute on function public.checkpoint_form_has_responses(uuid) to authenticated, service_role;
