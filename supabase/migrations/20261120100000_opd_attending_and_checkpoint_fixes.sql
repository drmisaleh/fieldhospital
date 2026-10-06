-- Two fixes from the OPD review against Epic's ambulatory workflow.
--
-- 1. The booking dialog names the visit's attending. An insert may now carry
--    attending_id; the guard checks it is an active clinician who writes
--    plans (set_encounter_attending's rule) instead of trusting it. With none
--    named it still falls to the creator. Seeds and the service role (no
--    auth.uid()) are not checked, as before.
--
-- 2. checkpoint_forms_due_for: an outpatient visit is never admitted. Since
--    20261118100000 a checked-in or booked-return OPD visit keeps its booking
--    in admission_date_time, which made every "On admission" form - and any
--    that holds discharge - fall due on outpatient visits. And a visit still
--    booked has not arrived, so "On arrival" forms wait for check-in.
--    Mirrored in CheckpointForm.dueFor (lib/data/models/checkpoint_form.dart).

-- ---------------------------------------------------------------------------
-- 1. guard_encounter_attending: a named attending must write plans.
-- ---------------------------------------------------------------------------
create or replace function public.guard_encounter_attending()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_creator uuid;
begin
  if tg_op = 'INSERT' then
    if new.attending_id is null then
      v_creator := coalesce(public.try_uuid(new.created_by), auth.uid());
      if exists (select 1 from public.profiles where id = v_creator) then
        new.attending_id := v_creator;
      end if;
    elsif auth.uid() is not null
      and not (new.attending_id = any (public.users_with_permission('create_clinical_plan'))) then
      raise exception 'The attending must be an active clinician who writes plans.'
        using errcode = '42501';
    end if;
    return new;
  end if;

  if new.attending_id is distinct from old.attending_id
     and auth.uid() is not null
     and coalesce(current_setting('app.attending_encounter', true), '') <> new.id::text then
    raise exception
      'The attending is changed with set_encounter_attending, not by editing the encounter.';
  end if;

  return new;
end;
$$;

revoke execute on function public.guard_encounter_attending() from public, anon;

-- ---------------------------------------------------------------------------
-- 2. checkpoint_forms_due_for: no admission forms on outpatient visits, and
--    no arrival forms before the patient arrives.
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
