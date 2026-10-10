-- Migration: 20261230400000_a_checkpoint_form_is_called_a_care_prompt.sql
-- Description: the messages a clinician reads say "care prompt".
--
-- The app now calls checkpoint forms "care prompts": the chart asks for them
-- when they fall due. Only the words a user reads change. Tables, functions
-- and the manage_checkpoint_forms permission keep their names, since rows and
-- code refer to them.
--
-- Two messages reach the screen:
--   - the discharge hold (checkpoint_forms_hold_discharge, 20261115100000);
--   - the permission refusal in save_checkpoint_form_response, whose latest
--     body (20261130200000) is repeated here unchanged apart from that line.

-- ---------------------------------------------------------------------------
-- 1. The discharge hold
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
    raise exception 'Sign the required care prompts first: %.', v_missing
      using errcode = '22023';
  end if;
  return new;
end;
$$;

comment on function public.checkpoint_forms_hold_discharge() is
  'Refuses to set encounters.discharge_date_time while a due care prompt '
  'that holds discharge is unsigned.';

revoke execute on function public.checkpoint_forms_hold_discharge() from public, anon;

-- ---------------------------------------------------------------------------
-- 2. Saving a response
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
    raise exception 'You do not have permission to fill in care prompts.'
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
  'Saves or signs one care prompt response, checking every value against '
  'its field. Signing a signed response again is an amendment; the earlier '
  'version moves into history. Needs edit_encounter.';

revoke execute on function public.save_checkpoint_form_response(uuid, uuid, jsonb, boolean, text, text) from public, anon;
grant execute on function public.save_checkpoint_form_response(uuid, uuid, jsonb, boolean, text, text) to authenticated, service_role;
