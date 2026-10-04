-- Migration: 20261115100000_checkpoint_forms_fall_due_and_hold_discharge.sql
-- Description: Which checkpoint forms an encounter owes, and no discharge
-- while a required one is unsigned.
--
-- 1. Due is worked out, not stored.
--
--    20261114100000 gave each form its rules ({event, filters}). Whether a
--    form is due is a question about facts the database already holds: the
--    encounter's type, service line, triage and admission; its orders and
--    their status; its operations and their procedures; the pathways opened
--    on it. checkpoint_forms_due answers it on demand, so nothing can fall
--    out of step with the record, and a form an administrator adds today is
--    due on every encounter it fits, including those already open.
--
--    A form filled once per operation, order or pathway is due once per
--    thing that happened: its source is that order or pathway. Every other
--    event makes it due once on the encounter.
--
-- 2. A keyword suggests; it does not oblige.
--
--    A rule that relies on procedure keywords ("colostomy") matches words
--    typed by a surgeon, and "colostomy reversal" contains "colostomy". So a
--    form made due only by a keyword rule is suggested: it is listed, and it
--    does not hold discharge. A rule that matches on structure (an event, a
--    category, a region, a pathway, a service line) obliges.
--
-- 3. Discharge waits for the required forms.
--
--    checkpoint_forms_hold_discharge, a trigger on encounters, refuses to set
--    discharge_date_time while a due, obliged form that holds discharge is
--    unsigned. A trigger rather than a check in execute_encounter_discharge,
--    because the OPD scheduling bar discharges by updating the row and
--    whatever discharges next should not be able to forget. An internal
--    transfer sets no discharge time and is not held. Migrations and the
--    service role (no auth.uid()) are not held either.
--
-- DATABASE IMPACT
--   func     checkpoint_rule_list           new; immutable helper
--   func     checkpoint_forms_due_for       new; definer, no caller check;
--                                           revoked from authenticated
--   func     checkpoint_forms_due           new; definer, needs
--                                           view_patient_chart; revoked from anon
--   trigger  encounters_checkpoint_forms_hold_discharge  new
--   breaking  a discharge with an unsigned required form is refused; no
--             form exists until an administrator builds one, so nothing
--             changes on deploy

-- ---------------------------------------------------------------------------
-- 1. A rule's filter as a list
-- ---------------------------------------------------------------------------
create or replace function public.checkpoint_rule_list(p_rule jsonb, p_key text)
returns text[]
language sql
immutable
set search_path = public
as $$
  select coalesce(
    array(
      select lower(btrim(v))
        from jsonb_array_elements_text(
               case when jsonb_typeof(p_rule -> p_key) = 'array'
                    then p_rule -> p_key else '[]'::jsonb end
             ) v
       where btrim(v) <> ''
    ),
    '{}'
  );
$$;

comment on function public.checkpoint_rule_list(jsonb, text) is
  'A checkpoint rule''s filter as lower-cased text, or an empty array when '
  'the rule does not set it. An empty filter matches everything.';

-- ---------------------------------------------------------------------------
-- 2. What an encounter owes
-- ---------------------------------------------------------------------------
create or replace function public.checkpoint_forms_due_for(p_encounter_id uuid)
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
  response_status        text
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
  -- Every rule of every active form, narrowed to this encounter's type and
  -- service line.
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
    -- Points in the encounter itself.
    select r.form_id, r.form_code, r.form_name, r.required_for_discharge,
           cardinality(r.keywords) > 0 as suggested,
           'encounter'::text as source_type, null::text as source_id,
           null::text as source_label
      from rules r cross join enc
     where (r.event = 'arrival')
        or (r.event = 'triage' and enc.triage_level is not null)
        or (r.event = 'admission'
            and (enc.type = 'admission' or enc.admission_date_time is not null))
        or (r.event = 'joined_service_line' and enc.service_line_id is not null)
        or (r.event = 'discharge_planned' and exists (
              select 1 from public.actions a
               where a.encounter_id = enc.id
                 and a.category = 'disposition'
                 and a.status not in ('cancelled', 'discontinued')))

    union all

    -- Each operation done: a surgery order completed, matched on its
    -- procedures.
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

    -- Each order placed, or completed, of the chosen categories.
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

    -- Each pathway opened on this encounter. A pregnancy names no encounter,
    -- so it belongs to the one it was recorded during.
    select r.form_id, r.form_code, r.form_name, r.required_for_discharge,
           cardinality(r.keywords) > 0, 'pathway', p.id::text, p.label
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
        select 'pregnancy', pg.id, 'Pregnancy'
          from public.pregnancies pg, enc
         where pg.patient_id = enc.patient_id
           and pg.created_at between enc."timestamp" and enc.window_end
      ) p on true
     where r.event = 'pathway_started'
       and (cardinality(public.checkpoint_rule_list(r.rule, 'pathway_kinds')) = 0
            or p.kind = any (public.checkpoint_rule_list(r.rule, 'pathway_kinds')))
  ),
  -- One row per form and source; obliged when any rule obliges.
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
         resp.id, resp.status
    from owed o
    left join public.checkpoint_form_responses resp
      on resp.form_id = o.form_id
     and resp.encounter_id = p_encounter_id
     and resp.source_type = o.source_type
     and coalesce(resp.source_id, '') = coalesce(o.source_id, '')
   order by o.required_for_discharge desc, o.suggested, o.form_name, o.source_label;
$$;

comment on function public.checkpoint_forms_due_for(uuid) is
  'The checkpoint forms encounter p_encounter_id owes, one row per form and '
  'source, with the response so far. No caller check: the discharge hold '
  'calls it. Clients call checkpoint_forms_due.';

revoke execute on function public.checkpoint_forms_due_for(uuid) from public, anon, authenticated;
grant execute on function public.checkpoint_forms_due_for(uuid) to service_role;

create or replace function public.checkpoint_forms_due(p_encounter_id uuid)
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
  response_status        text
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
  return query select * from public.checkpoint_forms_due_for(p_encounter_id);
end;
$$;

comment on function public.checkpoint_forms_due(uuid) is
  'The checkpoint forms an encounter owes, for the chart. Needs '
  'view_patient_chart.';

revoke execute on function public.checkpoint_forms_due(uuid) from public, anon;
grant execute on function public.checkpoint_forms_due(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. No discharge while a required form is unsigned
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
     and d.response_status is distinct from 'signed';

  if v_missing is not null then
    raise exception 'Sign the required checkpoint forms first: %.', v_missing
      using errcode = '22023';
  end if;
  return new;
end;
$$;

comment on function public.checkpoint_forms_hold_discharge() is
  'Refuses to set encounters.discharge_date_time while a due checkpoint form '
  'that holds discharge is unsigned.';

revoke execute on function public.checkpoint_forms_hold_discharge() from public, anon;

drop trigger if exists encounters_checkpoint_forms_hold_discharge on public.encounters;
create trigger encounters_checkpoint_forms_hold_discharge
  before update of discharge_date_time on public.encounters
  for each row execute function public.checkpoint_forms_hold_discharge();
