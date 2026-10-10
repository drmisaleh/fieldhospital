-- Migration: 20261230500000_a_care_prompt_holds_only_the_exits_it_names.sql
-- Description: a care prompt that holds discharge holds only the ways of
-- leaving it names, never a death or a patient leaving against advice; and a
-- rule takes only the filters its event reads.
--
-- 1. The discharge hold (20261115100000) refused every first setting of
--    discharge_date_time. execute_encounter_discharge sets it for every
--    disposition but an internal transfer, so a prompt required before an ER
--    patient goes home also refused recording that patient's death, the
--    admission to a ward, a referral out or a patient leaving against
--    advice. A form now lists the dispositions it holds
--    (holds_dispositions), chosen from discharge home, OPD follow-up,
--    referral and admission; it holds the first three by default, not
--    admission. A death or leaving against advice can never be listed, and
--    an internal transfer closes nothing.
--
-- 2. checkpoint_form_schema_errors (20261114100000) accepted any filter on
--    any event, but checkpoint_forms_due_for reads specialties and regions
--    only for an operation, order categories only for an order, pathway
--    kinds only for a pathway, and keywords only for an operation or an
--    order. 'On arrival, orthopaedics only' fell due on every arrival and
--    held every discharge; a stray keyword on an arrival rule made the form
--    "suggested", so it held nothing. The app writes only filters that apply
--    (CheckpointEvent.filters); the database now refuses the rest, and a
--    rule on the encounter itself or a pathway is never "suggested".
--
-- checkpoint_forms_due_for and checkpoint_forms_due gain a column
-- (holds_dispositions), so both are dropped and created again. Their bodies
-- are 20261130200000's and 20261115100000's with the changes above.
--
-- DATABASE IMPACT
--   table checkpoint_forms        + holds_dispositions encounter_disposition[]
--                                 not null, default home/OPD/referral;
--                                 checked: only those and admission, and at
--                                 least one when the form holds discharge
--   func  checkpoint_rule_filter_applies  new; which filters an event reads
--   func  checkpoint_form_schema_errors   replaced; a filter must apply to
--                                         its rule's event
--   func  checkpoint_forms_due_for        dropped and created; +
--                                         holds_dispositions; a keyword
--                                         suggests only where it is read
--   func  checkpoint_forms_due            dropped and created; + holds_dispositions
--   func  checkpoint_forms_hold_discharge replaced; holds only the listed
--                                         dispositions
--   data  rule filters an event does not read are taken off stored rules
--   grants  restated after each function
--   breaking  a form required for discharge no longer holds an admission
--             unless an administrator adds it

-- ---------------------------------------------------------------------------
-- 1. Which ways of leaving a form holds
-- ---------------------------------------------------------------------------
alter table public.checkpoint_forms
  add column if not exists holds_dispositions public.encounter_disposition[] not null
    default '{dischargeHome,scheduleOpd,referToHospital}';

alter table public.checkpoint_forms
  drop constraint if exists checkpoint_forms_holds_dispositions_holdable;
alter table public.checkpoint_forms
  add constraint checkpoint_forms_holds_dispositions_holdable
  check (holds_dispositions <@ '{dischargeHome,scheduleOpd,referToHospital,inpatientAdmission}'::public.encounter_disposition[]);

alter table public.checkpoint_forms
  drop constraint if exists checkpoint_forms_holds_some_disposition;
alter table public.checkpoint_forms
  add constraint checkpoint_forms_holds_some_disposition
  check (not required_for_discharge or cardinality(holds_dispositions) > 0);

comment on column public.checkpoint_forms.holds_dispositions is
  'The dispositions a due, unsigned form holds when required_for_discharge: '
  'any of dischargeHome, scheduleOpd, referToHospital, inpatientAdmission. '
  'A death or leaving against advice is never held.';

-- ---------------------------------------------------------------------------
-- 2. A rule takes only the filters its event reads
-- ---------------------------------------------------------------------------
create or replace function public.checkpoint_rule_filter_applies(
  p_event  text,
  p_filter text
)
returns boolean
language sql
immutable
set search_path = public
as $$
  select p_filter in ('service_line_ids', 'service_types')
      or (p_event = 'operation_signed'
          and p_filter in ('specialties', 'regions', 'keywords'))
      or (p_event in ('action_ordered', 'action_completed')
          and p_filter in ('action_categories', 'keywords'))
      or (p_event = 'pathway_started' and p_filter = 'pathway_kinds');
$$;

comment on function public.checkpoint_rule_filter_applies(text, text) is
  'Whether checkpoint_forms_due_for reads filter p_filter for a rule of '
  'event p_event. Mirrors CheckpointEvent.filters in the app.';

-- Rules stored before this check: drop what their event never read. What
-- falls due does not change; a keyword on an encounter event no longer makes
-- the form a suggestion.
update public.checkpoint_forms f
   set triggers = (
         select coalesce(jsonb_agg(
                  (select coalesce(jsonb_object_agg(e.k, e.v), '{}'::jsonb)
                     from jsonb_each(r.rule) as e(k, v)
                    where e.k = 'event'
                       or public.checkpoint_rule_filter_applies(r.rule ->> 'event', e.k))
                  order by r.ord), '[]'::jsonb)
           from jsonb_array_elements(f.triggers) with ordinality as r(rule, ord))
 where jsonb_typeof(f.triggers) = 'array'
   and exists (
         select 1
           from jsonb_array_elements(f.triggers) as r(rule)
          where jsonb_typeof(r.rule) = 'object'
            and exists (
                  select 1 from jsonb_object_keys(r.rule) as k
                   where k <> 'event'
                     and not public.checkpoint_rule_filter_applies(r.rule ->> 'event', k)));

create or replace function public.checkpoint_form_schema_errors(
  p_fields   jsonb,
  p_triggers jsonb
)
returns text
language plpgsql
immutable
set search_path = public
as $$
declare
  v_field   jsonb;
  v_option  jsonb;
  v_rule    jsonb;
  v_key     text;
  v_type    text;
  v_label   text;
  v_keys    text[] := '{}';
  v_codes   text[];
  v_live    int;
  v_filter  text;
begin
  if jsonb_typeof(p_fields) is distinct from 'array' then
    return 'The fields must be a list.';
  end if;

  for v_field in select * from jsonb_array_elements(p_fields) loop
    if jsonb_typeof(v_field) is distinct from 'object' then
      return 'Each field must be an object.';
    end if;
    v_key   := v_field ->> 'key';
    v_type  := v_field ->> 'type';
    v_label := btrim(coalesce(v_field ->> 'label', ''));
    if v_key is null or v_key !~ '^[a-z][a-z0-9_]{0,62}$' then
      return format('The field key "%s" must start with a letter and use '
                    'lower-case letters, digits and underscores.',
                    coalesce(v_key, ''));
    end if;
    if v_key = any (v_keys) then
      return format('Two fields share the key "%s".', v_key);
    end if;
    v_keys := v_keys || v_key;
    if v_label = '' then
      return format('The field "%s" needs a label.', v_key);
    end if;
    if v_type is null or v_type not in (
      'text', 'long_text', 'number', 'integer', 'date', 'datetime',
      'yes_no', 'single_choice', 'multi_choice'
    ) then
      return format('The field "%s" has an unknown type "%s".',
                    v_label, coalesce(v_type, ''));
    end if;

    if v_type in ('number', 'integer') then
      if coalesce(jsonb_typeof(v_field -> 'min'), 'null') not in ('number', 'null')
         or coalesce(jsonb_typeof(v_field -> 'max'), 'null') not in ('number', 'null') then
        return format('The limits of "%s" must be numbers.', v_label);
      end if;
      if jsonb_typeof(v_field -> 'min') = 'number'
         and jsonb_typeof(v_field -> 'max') = 'number'
         and (v_field ->> 'min')::numeric > (v_field ->> 'max')::numeric then
        return format('The lowest value of "%s" is above its highest.', v_label);
      end if;
    end if;

    if v_type in ('single_choice', 'multi_choice') then
      if jsonb_typeof(v_field -> 'options') is distinct from 'array' then
        return format('The choice "%s" needs its options.', v_label);
      end if;
      v_codes := '{}';
      v_live  := 0;
      for v_option in select * from jsonb_array_elements(v_field -> 'options') loop
        if v_option ->> 'code' is null
           or (v_option ->> 'code') !~ '^[a-z0-9][a-z0-9_]{0,62}$' then
          return format('An option of "%s" has the code "%s"; use lower-case '
                        'letters, digits and underscores.',
                        v_label, coalesce(v_option ->> 'code', ''));
        end if;
        if (v_option ->> 'code') = any (v_codes) then
          return format('Two options of "%s" share the code "%s".',
                        v_label, v_option ->> 'code');
        end if;
        v_codes := v_codes || (v_option ->> 'code');
        if btrim(coalesce(v_option ->> 'label', '')) = '' then
          return format('An option of "%s" needs a label.', v_label);
        end if;
        if not coalesce((v_option ->> 'retired')::boolean, false) then
          v_live := v_live + 1;
        end if;
      end loop;
      if v_live < 1 and not coalesce((v_field ->> 'retired')::boolean, false) then
        return format('The choice "%s" needs at least one option.', v_label);
      end if;
    end if;
  end loop;

  if jsonb_typeof(p_triggers) is distinct from 'array' then
    return 'The rules for when the form is due must be a list.';
  end if;
  for v_rule in select * from jsonb_array_elements(p_triggers) loop
    if jsonb_typeof(v_rule) is distinct from 'object' then
      return 'Each rule for when the form is due must be an object.';
    end if;
    if coalesce(v_rule ->> 'event', '') not in (
      'arrival', 'triage', 'admission', 'joined_service_line',
      'operation_signed', 'action_ordered', 'action_completed',
      'pathway_started', 'discharge_planned', 'manual'
    ) then
      return format('"%s" is not a checkpoint.', coalesce(v_rule ->> 'event', ''));
    end if;
    for v_filter in select jsonb_object_keys(v_rule) loop
      continue when v_filter = 'event';
      if v_filter not in (
        'service_line_ids', 'service_types', 'action_categories',
        'specialties', 'regions', 'keywords', 'pathway_kinds'
      ) then
        return format('"%s" is not a filter a rule can take.', v_filter);
      end if;
      if jsonb_typeof(v_rule -> v_filter) is distinct from 'array' then
        return format('The filter "%s" must be a list.', v_filter);
      end if;
      -- A filter the event never reads would leave the rule wider than it
      -- looks.
      if not public.checkpoint_rule_filter_applies(v_rule ->> 'event', v_filter) then
        return format('A rule on "%s" cannot be narrowed by "%s".',
                      v_rule ->> 'event', v_filter);
      end if;
    end loop;
  end loop;

  return null;
end;
$$;

comment on function public.checkpoint_form_schema_errors(jsonb, jsonb) is
  'Why a form''s fields or rules are not valid, in words, or null when they '
  'are.';

-- ---------------------------------------------------------------------------
-- 3. What an encounter owes, with the dispositions each form holds
-- ---------------------------------------------------------------------------
drop function if exists public.checkpoint_forms_due(uuid);
drop function if exists public.checkpoint_forms_due_for(uuid);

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
    -- Points in the encounter itself. No keyword is read here, so none
    -- makes the form a suggestion.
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
    -- so it belongs to the one it was recorded during. No keyword is read
    -- here either.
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
        -- 'Left femur fracture': the fracture recorded on this encounter.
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
         resp.id, resp.status,
         f.holds_dispositions::text[]
    from owed o
    join public.checkpoint_forms f on f.id = o.form_id
    left join public.checkpoint_form_responses resp
      on resp.form_id = o.form_id
     and resp.encounter_id = p_encounter_id
     and resp.source_type = o.source_type
     and coalesce(resp.source_id, '') = coalesce(o.source_id, '')
   order by o.required_for_discharge desc, o.suggested, o.form_name, o.source_label;
$$;

comment on function public.checkpoint_forms_due_for(uuid) is
  'The care prompts encounter p_encounter_id owes, one row per form and '
  'source, with the response so far and the dispositions the form holds. '
  'No caller check: the discharge hold calls it. Clients call '
  'checkpoint_forms_due.';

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
  return query select * from public.checkpoint_forms_due_for(p_encounter_id);
end;
$$;

comment on function public.checkpoint_forms_due(uuid) is
  'The care prompts an encounter owes, for the chart. Needs '
  'view_patient_chart.';

revoke execute on function public.checkpoint_forms_due(uuid) from public, anon;
grant execute on function public.checkpoint_forms_due(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. The hold, for the dispositions a form names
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

  -- Every discharge names its disposition on the same update; one that
  -- names none is held by every form, as before.
  select string_agg(d.form_name
                    || coalesce(' (' || d.source_label || ')', ''),
                    ', ' order by d.form_name, d.source_label)
    into v_missing
    from public.checkpoint_forms_due_for(new.id) d
   where d.required_for_discharge
     and not d.suggested
     and d.response_status is distinct from 'signed'
     and (new.disposition is null
          or new.disposition::text = any (d.holds_dispositions));

  if v_missing is not null then
    raise exception 'Sign the required care prompts first: %.', v_missing
      using errcode = '22023';
  end if;
  return new;
end;
$$;

comment on function public.checkpoint_forms_hold_discharge() is
  'Refuses to set encounters.discharge_date_time while a due care prompt '
  'that holds the new disposition is unsigned. A death or leaving against '
  'advice is never held.';

revoke execute on function public.checkpoint_forms_hold_discharge() from public, anon;
