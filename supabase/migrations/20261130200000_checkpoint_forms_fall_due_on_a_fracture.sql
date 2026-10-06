-- Migration: 20261130200000_checkpoint_forms_fall_due_on_a_fracture.sql
-- Description: A recorded fracture is a pathway a checkpoint form can fall
-- due on, as a stoma, a stump, a pregnancy or a course of therapy already is.
--
-- A department that wants the same questions answered for every fracture -
-- mechanism and time to theatre for the audit, the antibiotics given for an
-- open one, a consent to an external fixator - had no checkpoint to hang
-- them on: "a pathway started" knew five kinds, and a fracture (20261128200000)
-- was not one of them. Now a rule of kind 'fracture' makes its form due on the
-- encounter the fracture was recorded during, once per fracture, labelled with
-- the fracture ('Left femur fracture'), and a response may be filed against
-- the fracture as its source.
--
-- Both functions are their latest versions with one branch added; nothing
-- else in them changes:
--   checkpoint_forms_due_for       from 20261120100000
--   save_checkpoint_form_response  from 20261114100000
-- 'fracture' needs no change to checkpoint_form_schema_errors, which checks
-- that pathway_kinds is a list and leaves its values to the app.
--
-- DATABASE IMPACT
--   func  checkpoint_forms_due_for        replaced; + fractures recorded on
--                                         the encounter
--   func  save_checkpoint_form_response   replaced; a fracture is a pathway
--                                         source the patient may own
--   grants  unchanged (restated after each function)
--   breaking  none

-- ---------------------------------------------------------------------------
-- 1. What an encounter owes, now including its fractures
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

-- ---------------------------------------------------------------------------
-- 2. A response may be filed for the patient's fracture
-- ---------------------------------------------------------------------------
create or replace function public.save_checkpoint_form_response(
  p_form_id      uuid,
  p_encounter_id uuid,
  p_values       jsonb,
  p_sign         boolean default false,
  p_source_type  text default 'encounter',
  p_source_id    text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       uuid := auth.uid();
  v_sign      boolean := coalesce(p_sign, false);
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
begin
  if not public.has_permission('edit_encounter') then
    raise exception 'You do not have permission to fill in checkpoint forms.'
      using errcode = '42501';
  end if;

  select * into v_form from public.checkpoint_forms where id = p_form_id;
  if not found then
    raise exception 'The form was not found.' using errcode = 'P0002';
  end if;

  select patient_id into v_patient from public.encounters where id = p_encounter_id;
  if v_patient is null then
    raise exception 'The encounter was not found.' using errcode = 'P0002';
  end if;

  if v_source not in ('encounter', 'action', 'pathway') then
    raise exception '"%" is not something a form can be filled for.', v_source
      using errcode = '22023';
  end if;
  if v_source = 'encounter' then
    v_source_id := null;
  elsif v_source_id is null then
    raise exception 'Say which % the form is for.', v_source using errcode = '22023';
  elsif v_source = 'action' and not exists (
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

  select * into v_existing
    from public.checkpoint_form_responses
   where form_id = p_form_id
     and encounter_id = p_encounter_id
     and source_type = v_source
     and coalesce(source_id, '') = coalesce(v_source_id, '')
   for update;

  if v_existing.id is null and not v_form.active then
    raise exception 'The form "%" is no longer in use.', v_form.name
      using errcode = '22023';
  end if;
  if v_existing.status = 'signed' and not v_sign then
    raise exception 'A signed form is amended and signed again, not saved as a draft.'
      using errcode = '22023';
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

  -- Each value against its field. A blank value is no value.
  for v_field in select * from jsonb_array_elements(v_form.fields) loop
    v_key   := v_field ->> 'key';
    v_type  := v_field ->> 'type';
    v_label := v_field ->> 'label';
    v_value := v_values -> v_key;
    v_prior := v_existing."values" -> v_key;

    if v_value is not null and (
         jsonb_typeof(v_value) = 'null'
         or (jsonb_typeof(v_value) = 'string' and btrim(v_value #>> '{}') = '')
         or (jsonb_typeof(v_value) = 'array' and jsonb_array_length(v_value) = 0)
       ) then
      v_value := null;
    end if;

    if v_value is null then
      if v_sign
         and coalesce((v_field ->> 'required')::boolean, false)
         and not coalesce((v_field ->> 'retired')::boolean, false) then
        raise exception '"%" is required.', v_label using errcode = '22023';
      end if;
      continue;
    end if;

    -- A retired field keeps the answer it already had, and takes no new one.
    if coalesce((v_field ->> 'retired')::boolean, false)
       and v_value is distinct from v_prior then
      raise exception '"%" is no longer asked.', v_label using errcode = '22023';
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
        if jsonb_typeof(v_value) <> 'string'
           or v_text !~ '^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}' then
          raise exception '"%" must be a date and time.', v_label using errcode = '22023';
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

  if v_existing.id is null then
    insert into public.checkpoint_form_responses
      (form_id, form_version, encounter_id, patient_id, source_type, source_id,
       "values", form_snapshot, status, entered_by, entered_by_name, entered_at,
       signed_by, signed_by_name, signed_at)
    values
      (v_form.id, v_form.version, p_encounter_id, v_patient, v_source, v_source_id,
       v_clean,
       jsonb_build_object('name', v_form.name, 'fields', v_form.fields),
       case when v_sign then 'signed' else 'draft' end,
       v_uid, v_name, now(),
       case when v_sign then v_uid end,
       case when v_sign then v_name end,
       case when v_sign then now() end)
    returning id into v_id;
    return v_id;
  end if;

  update public.checkpoint_form_responses
     set form_version    = v_form.version,
         "values"        = v_clean,
         form_snapshot   = jsonb_build_object('name', v_form.name, 'fields', v_form.fields),
         status          = case when v_sign then 'signed' else 'draft' end,
         entered_by      = v_uid,
         entered_by_name = v_name,
         entered_at      = now(),
         signed_by       = case when v_sign then v_uid end,
         signed_by_name  = case when v_sign then v_name end,
         signed_at       = case when v_sign then now() end,
         amended_at      = case when v_existing.status = 'signed' then now() else amended_at end,
         history         = case
                             when v_existing.status = 'signed' then
                               history || jsonb_build_array(jsonb_build_object(
                                 'values',         v_existing."values",
                                 'form_version',   v_existing.form_version,
                                 'signed_by',      v_existing.signed_by,
                                 'signed_by_name', v_existing.signed_by_name,
                                 'signed_at',      v_existing.signed_at))
                             else history
                           end,
         updated_at      = now()
   where id = v_existing.id;
  return v_existing.id;
end;
$$;

comment on function public.save_checkpoint_form_response(uuid, uuid, jsonb, boolean, text, text) is
  'Saves or signs one checkpoint form response, checking every value against '
  'its field. Signing a signed response again is an amendment; the earlier '
  'version moves into history. Needs edit_encounter.';

revoke execute on function public.save_checkpoint_form_response(uuid, uuid, jsonb, boolean, text, text) from public, anon;
grant execute on function public.save_checkpoint_form_response(uuid, uuid, jsonb, boolean, text, text) to authenticated, service_role;
