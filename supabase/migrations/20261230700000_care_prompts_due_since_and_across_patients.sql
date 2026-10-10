-- Migration: 20261230700000_care_prompts_due_since_and_across_patients.sql
-- Description: a due care prompt says since when it is due, and a board
-- can ask what many visits owe at once.
--
-- 1. checkpoint_forms_owed_now, checkpoint_forms_due_for and
--    checkpoint_forms_due gain due_since: when what made the prompt due
--    happened. The visit's events read its own times (arrival and triage
--    their time, admission its admission time, a planned discharge the
--    disposition order); an order is due from when it was placed, or last
--    changed once completed; a pathway from when it was recorded. A
--    prompt due for several reasons is due since the first. Visits frozen
--    before this (20261230600000) read null.
--
-- 2. checkpoint_forms_due_summary(encounter ids) answers, for each visit,
--    how many prompts are still to fill in (obliged, neither signed nor not
--    applicable), how many of those hold discharge, and since when the
--    oldest is due: a board shows a chip, the chart the prompts. It hides a
--    confidential episode as checkpoint_forms_due does.
--
-- Bodies are 20261230600000's with due_since added; nothing else changes.
-- Dropped and created again, since their columns change; the hold, the
-- freeze and the write functions call them by name.
--
-- DATABASE IMPACT
--   func  checkpoint_forms_owed_now     dropped and created; + due_since
--   func  checkpoint_forms_due_for      dropped and created; + due_since
--   func  checkpoint_forms_due          dropped and created; + due_since
--   func  checkpoint_forms_due_summary  new; needs view_patient_chart
--   grants  restated after each function
--   breaking  none (the app reads the new column when it is there)

drop function if exists public.checkpoint_forms_due(uuid);
drop function if exists public.checkpoint_forms_due_for(uuid);
drop function if exists public.checkpoint_forms_owed_now(uuid);

-- ---------------------------------------------------------------------------
-- 1. What a visit owes by the rules now, and since when
-- ---------------------------------------------------------------------------
create function public.checkpoint_forms_owed_now(p_encounter_id uuid)
returns table (
  form_id                uuid,
  form_code              text,
  form_name              text,
  required_for_discharge boolean,
  suggested              boolean,
  source_type            text,
  source_id              text,
  source_label           text,
  holds_dispositions     text[],
  due_since              timestamptz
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
  planned as (
    select min(a.created_at) as at
      from public.actions a
     where a.encounter_id = p_encounter_id
       and a.category = 'disposition'
       and a.status not in ('cancelled', 'discontinued')
  ),
  hits as (
    select r.form_id, r.form_code, r.form_name, r.required_for_discharge,
           false as suggested,
           'encounter'::text as source_type, null::text as source_id,
           null::text as source_label,
           case r.event
             when 'triage' then coalesce(enc.triaged_at, enc."timestamp")
             when 'admission' then coalesce(enc.admission_date_time, enc."timestamp")
             when 'discharge_planned' then (select at from planned)
             else enc."timestamp"
           end as due_since
      from rules r cross join enc
     where (r.event = 'arrival' and not coalesce(enc.is_admission_scheduled, false))
        or (r.event = 'triage' and enc.triage_level is not null)
        or (r.event = 'admission'
            and (enc.type = 'admission'
                 or (enc.admission_date_time is not null and enc.type <> 'opd')))
        or (r.event = 'joined_service_line' and enc.service_line_id is not null)
        or (r.event = 'discharge_planned' and (select at from planned) is not null)

    union all

    select r.form_id, r.form_code, r.form_name, r.required_for_discharge,
           cardinality(r.keywords) > 0, 'action', a.id::text, a.title,
           a.updated_at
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
           cardinality(r.keywords) > 0, 'action', a.id::text, a.title,
           case r.event when 'action_completed' then a.updated_at else a.created_at end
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
           false, 'pathway', p.id::text, p.label, p.created_at
      from rules r
      join (
        select 'stoma' as kind, s.id, 'Stoma pathway' as label, s.created_at
          from public.stoma_pathways s where s.creation_encounter_id = p_encounter_id
        union all
        select 'stump', s.id, 'Stump pathway', s.created_at
          from public.stump_pathways s where s.amputation_encounter_id = p_encounter_id
        union all
        select 'physiotherapy', e.id, 'Physiotherapy episode', e.created_at
          from public.physio_episodes e where e.opened_encounter_id = p_encounter_id
        union all
        select 'mhpss', e.id, 'MHPSS episode', e.created_at
          from public.mhpss_episodes e where e.opened_encounter_id = p_encounter_id
        union all
        select 'fracture', f.id,
               concat_ws(' ',
                 case when f.side <> 'na' then initcap(f.side) end,
                 f.bone, 'fracture'),
               f.created_at
          from public.fractures f where f.encounter_id = p_encounter_id
        union all
        select 'pregnancy', pg.id, 'Pregnancy', pg.created_at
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
           h.source_type, h.source_id, min(h.source_label) as source_label,
           min(h.due_since) as due_since
      from hits h
     group by h.form_id, h.form_code, h.form_name, h.required_for_discharge,
              h.source_type, h.source_id
  )
  select o.form_id, o.form_code, o.form_name, o.required_for_discharge,
         o.suggested, o.source_type, o.source_id, o.source_label,
         f.holds_dispositions::text[], o.due_since
    from owed o
    join public.checkpoint_forms f on f.id = o.form_id;
$$;

comment on function public.checkpoint_forms_owed_now(uuid) is
  'The care prompts a visit owes by the rules as they stand now, and since '
  'when, without the responses. checkpoint_forms_due_for reads it while the '
  'visit is open; the freeze reads it at discharge.';

revoke execute on function public.checkpoint_forms_owed_now(uuid) from public, anon, authenticated;
grant execute on function public.checkpoint_forms_owed_now(uuid) to service_role;

-- ---------------------------------------------------------------------------
-- 2. What a visit owes, with the response so far
-- ---------------------------------------------------------------------------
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
  holds_dispositions     text[],
  due_since              timestamptz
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
           x.holds_dispositions, x.due_since
      from enc, frozen,
           jsonb_to_recordset(frozen.owed) as x(
             form_id uuid, form_code text, form_name text,
             required_for_discharge boolean, suggested boolean,
             source_type text, source_id text, source_label text,
             holds_dispositions text[], due_since timestamptz)
     where enc.cancelled_at is null
       and enc.discharge_date_time is not null
  )
  select o.form_id, o.form_code, o.form_name, o.required_for_discharge,
         o.suggested, o.source_type, o.source_id, o.source_label,
         resp.id, resp.status, o.holds_dispositions, o.due_since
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
  'response so far and since when it is due: by the rules while it is '
  'open, as frozen once discharged, none once cancelled. No caller check: '
  'the hold calls it. Clients call checkpoint_forms_due.';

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
  holds_dispositions     text[],
  due_since              timestamptz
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

-- ---------------------------------------------------------------------------
-- 3. What many visits owe, for a board
-- ---------------------------------------------------------------------------
create or replace function public.checkpoint_forms_due_summary(p_encounter_ids uuid[])
returns table (
  encounter_id uuid,
  to_fill      int,
  holding      int,
  due_since    timestamptz
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not (public.is_active_user() and public.has_permission('view_patient_chart')) then
    raise exception 'You do not have permission to read these charts.'
      using errcode = '42501';
  end if;
  if cardinality(coalesce(p_encounter_ids, '{}')) > 500 then
    raise exception 'Ask for at most 500 visits at a time.' using errcode = '22023';
  end if;
  return query
    select e.id,
           count(*)::int,
           (count(*) filter (where d.required_for_discharge))::int,
           min(d.due_since)
      from unnest(p_encounter_ids) as e(id)
      cross join lateral public.checkpoint_forms_due_for(e.id) d
     where not d.suggested
       and d.response_status is distinct from 'signed'
       and d.response_status is distinct from 'waived'
       and not public.checkpoint_source_sealed(d.source_type, d.source_id)
     group by e.id;
end;
$$;

comment on function public.checkpoint_forms_due_summary(uuid[]) is
  'For each of up to 500 visits with care prompts still to fill in: how '
  'many (obliged, neither signed nor not applicable), how many of them hold '
  'discharge, and since when the oldest is due. Visits owing nothing are '
  'left out. Needs view_patient_chart.';

revoke execute on function public.checkpoint_forms_due_summary(uuid[]) from public, anon;
grant execute on function public.checkpoint_forms_due_summary(uuid[]) to authenticated, service_role;
