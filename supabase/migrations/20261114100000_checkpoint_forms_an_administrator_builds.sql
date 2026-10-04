-- Migration: 20261114100000_checkpoint_forms_an_administrator_builds.sql
-- Description: Forms an administrator builds, filled in at an encounter's
-- checkpoints.
--
-- 1. Data a department wants at a fixed point had nowhere to go.
--
--    "Date of injury" on arrival, a set of answers after a particular
--    operation, a closing checklist before discharge: each was either a
--    sentence in a note, where no report can count it, or a deployment.
--    checkpoint_forms makes the question set a catalogue row, like a note
--    type's sections (20260925100000): an administrator adds the fields,
--    their types and their options, and says when the form falls due.
--
-- 2. The key is the identity, the label is the label.
--
--    Each field is {key, label, type, ...}; a response stores its value
--    under the key, and a choice stores the option's code, never its label.
--    Renaming a field or fixing an option's spelling changes what every
--    clinician sees and rewrites no answer. So once a form has responses, a
--    field or an option is retired, never removed, and a field's type never
--    changes (checkpoint_forms_guard).
--
-- 3. When a form falls due is data too.
--
--    triggers is a list of {event, filters}: arrival, triage, admission,
--    joining a service line, an operation signed, an action ordered or
--    completed, a pathway started, discharge being planned, or manual. Any
--    one rule makes the form due. Filters narrow it: service lines, service
--    types, action categories, specialties, anatomical regions, procedure
--    keywords, pathway kinds. This migration stores and checks the rules;
--    working out which forms are due, and holding discharge until the
--    required ones are signed, comes in a later migration.
--
-- 4. A response is saved through one function.
--
--    save_checkpoint_form_response checks every value against its field's
--    type (a datetime parses, a choice is one of the codes, a number is in
--    range, a required field is filled before signing), stamps who and when,
--    and keeps a copy of the form as it was answered, so a response reads
--    the same after the form is edited. Signing again is an amendment: the
--    signed values move into history first. The table has no write policy;
--    the function is the only way in.
--
-- DATABASE IMPACT
--   table  checkpoint_forms            new; catalogue, read by any active
--                                      user, written with manage_checkpoint_forms
--   table  checkpoint_form_responses   new; chart data (view_patient_chart),
--                                      written only by the function below
--   func   save_checkpoint_form_response  new; security definer, needs
--                                      edit_encounter; revoked from anon
--   perms  manage_checkpoint_forms     new; granted to admin
--   index  one response per form, encounter and source
--   realtime  both tables join supabase_realtime
--   breaking  none; nothing existing reads or writes these tables

-- ---------------------------------------------------------------------------
-- 1. The catalogue
-- ---------------------------------------------------------------------------
create table if not exists public.checkpoint_forms (
  id                      uuid primary key default gen_random_uuid(),
  code                    text not null unique
                          check (code ~ '^[a-z][a-z0-9_]{0,62}$'),
  name                    text not null check (btrim(name) <> ''),
  description             text,
  fields                  jsonb not null default '[]'::jsonb
                          check (jsonb_typeof(fields) = 'array'),
  triggers                jsonb not null default '[]'::jsonb
                          check (jsonb_typeof(triggers) = 'array'),
  required_for_discharge  boolean not null default false,
  active                  boolean not null default true,
  sort_order              int not null default 0,
  version                 int not null default 1,
  created_at              timestamptz not null default now(),
  updated_at              timestamptz not null default now()
);

comment on table public.checkpoint_forms is
  'Forms an administrator builds: typed fields filled in at an encounter''s '
  'checkpoints. fields and triggers are checked by checkpoint_forms_guard.';
comment on column public.checkpoint_forms.fields is
  'Ordered [{key, label, type, required, help, unit, min, max, allow_future, '
  'options: [{code, label, retired}], retired}]. type is one of text, '
  'long_text, number, integer, date, datetime, yes_no, single_choice, '
  'multi_choice. The key is what a response stores its value under and '
  'never changes; the label may.';
comment on column public.checkpoint_forms.triggers is
  'When the form falls due: [{event, service_line_ids, service_types, '
  'action_categories, specialties, regions, keywords, pathway_kinds}]. Any '
  'one rule makes it due. An empty list means the form is only ever '
  'started by hand.';
comment on column public.checkpoint_forms.required_for_discharge is
  'A due form that is not signed holds discharge.';
comment on column public.checkpoint_forms.version is
  'Bumped whenever fields change; a response records the version it '
  'answered.';

-- ---------------------------------------------------------------------------
-- 2. What a valid form looks like
--
-- One function, so the message an administrator sees names the field that
-- is wrong rather than a constraint.
-- ---------------------------------------------------------------------------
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
    end loop;
  end loop;

  return null;
end;
$$;

comment on function public.checkpoint_form_schema_errors(jsonb, jsonb) is
  'Why a form''s fields or rules are not valid, in words, or null when they '
  'are.';

-- ---------------------------------------------------------------------------
-- 3. Responses
-- ---------------------------------------------------------------------------
create table if not exists public.checkpoint_form_responses (
  id               uuid primary key default gen_random_uuid(),
  form_id          uuid not null references public.checkpoint_forms (id) on delete restrict,
  form_version     int not null,
  encounter_id     uuid not null references public.encounters (id),
  patient_id       uuid not null references public.patients (id),
  source_type      text not null default 'encounter'
                   check (source_type in ('encounter', 'action', 'pathway')),
  source_id        text,
  "values"         jsonb not null default '{}'::jsonb
                   check (jsonb_typeof("values") = 'object'),
  form_snapshot    jsonb not null,
  status           text not null default 'draft'
                   check (status in ('draft', 'signed')),
  entered_by       uuid,
  entered_by_name  text,
  entered_at       timestamptz not null default now(),
  signed_by        uuid,
  signed_by_name   text,
  signed_at        timestamptz,
  amended_at       timestamptz,
  history          jsonb not null default '[]'::jsonb
                   check (jsonb_typeof(history) = 'array'),
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint checkpoint_form_responses_source_id_matches
    check ((source_type = 'encounter') = (source_id is null)),
  constraint checkpoint_form_responses_signed_has_time
    check ((status = 'signed') = (signed_at is not null))
);

comment on table public.checkpoint_form_responses is
  'One filled form per form, encounter and source (the order or pathway '
  'that made it due; none for an encounter checkpoint). Written only by '
  'save_checkpoint_form_response.';
comment on column public.checkpoint_form_responses."values" is
  '{field key: value}. Dates are YYYY-MM-DD, datetimes ISO 8601 with an '
  'offset, a choice the option code, a multi choice a list of codes.';
comment on column public.checkpoint_form_responses.form_snapshot is
  'The form''s name and fields as they were when this response was last '
  'saved, so it reads the same after the form is edited.';
comment on column public.checkpoint_form_responses.history is
  'Earlier signed versions, oldest first: {values, form_version, signed_by, '
  'signed_by_name, signed_at}.';

create unique index if not exists checkpoint_form_responses_one_per_source
  on public.checkpoint_form_responses
     (form_id, encounter_id, source_type, coalesce(source_id, ''));
create index if not exists checkpoint_form_responses_encounter_idx
  on public.checkpoint_form_responses (encounter_id);
create index if not exists checkpoint_form_responses_patient_idx
  on public.checkpoint_form_responses (patient_id);

-- ---------------------------------------------------------------------------
-- 4. The guard: valid on every write, and answers never orphaned
-- ---------------------------------------------------------------------------
create or replace function public.checkpoint_forms_guard()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_error     text;
  v_old       jsonb;
  v_new       jsonb;
  v_old_opt   jsonb;
begin
  v_error := public.checkpoint_form_schema_errors(new.fields, new.triggers);
  if v_error is not null then
    raise exception '%', v_error using errcode = '22023';
  end if;

  if tg_op = 'INSERT' then
    new.version := 1;
    return new;
  end if;

  if new.code is distinct from old.code then
    raise exception 'A form''s code does not change; its responses are filed under it.'
      using errcode = '22023';
  end if;

  new.updated_at := now();
  new.version := case
    when new.fields is distinct from old.fields then old.version + 1
    else old.version
  end;

  if not exists (
    select 1 from public.checkpoint_form_responses where form_id = old.id
  ) then
    return new;
  end if;

  -- Every field and option an answer may hold stays, under the same key,
  -- with the same type. Retiring hides it from new answers.
  for v_old in select * from jsonb_array_elements(old.fields) loop
    v_new := null;
    select f into v_new
      from jsonb_array_elements(new.fields) f
     where f ->> 'key' = v_old ->> 'key';
    if v_new is null then
      raise exception 'The field "%" has answers; retire it instead of removing it.',
        v_old ->> 'label' using errcode = '22023';
    end if;
    if v_new ->> 'type' is distinct from v_old ->> 'type' then
      raise exception 'The field "%" has answers, so its type cannot change. Retire it and add a new field.',
        v_old ->> 'label' using errcode = '22023';
    end if;
    if v_old ->> 'type' in ('single_choice', 'multi_choice') then
      for v_old_opt in select * from jsonb_array_elements(v_old -> 'options') loop
        if not exists (
          select 1 from jsonb_array_elements(v_new -> 'options') o
           where o ->> 'code' = v_old_opt ->> 'code'
        ) then
          raise exception 'The option "%" of "%" has answers; retire it instead of removing it.',
            v_old_opt ->> 'label', v_old ->> 'label' using errcode = '22023';
        end if;
      end loop;
    end if;
  end loop;

  return new;
end;
$$;

drop trigger if exists checkpoint_forms_guard on public.checkpoint_forms;
create trigger checkpoint_forms_guard
  before insert or update on public.checkpoint_forms
  for each row execute function public.checkpoint_forms_guard();

-- ---------------------------------------------------------------------------
-- 5. Permission and policies
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['manage_checkpoint_forms']) as code
),
updated_at = now()
where id = 'admin';

alter table public.checkpoint_forms enable row level security;
alter table public.checkpoint_form_responses enable row level security;

drop policy if exists checkpoint_forms_select on public.checkpoint_forms;
create policy checkpoint_forms_select on public.checkpoint_forms
  for select using (public.is_active_user());

-- No delete: a form with answers is deactivated, and the foreign key from
-- responses would refuse it anyway.
drop policy if exists checkpoint_forms_insert on public.checkpoint_forms;
create policy checkpoint_forms_insert on public.checkpoint_forms
  for insert with check (public.has_permission('manage_checkpoint_forms'));

drop policy if exists checkpoint_forms_update on public.checkpoint_forms;
create policy checkpoint_forms_update on public.checkpoint_forms
  for update using (public.has_permission('manage_checkpoint_forms'))
  with check (public.has_permission('manage_checkpoint_forms'));

drop policy if exists checkpoint_form_responses_select on public.checkpoint_form_responses;
create policy checkpoint_form_responses_select on public.checkpoint_form_responses
  for select using (
    public.is_active_user() and public.has_permission('view_patient_chart')
  );

grant select, insert, update on public.checkpoint_forms to authenticated;
grant select on public.checkpoint_form_responses to authenticated;

-- ---------------------------------------------------------------------------
-- 6. Saving a response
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

-- ---------------------------------------------------------------------------
-- 7. Realtime
-- ---------------------------------------------------------------------------
do $$
declare
  v_table text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    return;
  end if;
  foreach v_table in array array['checkpoint_forms', 'checkpoint_form_responses'] loop
    if not exists (
      select 1 from pg_publication_tables
       where pubname = 'supabase_realtime'
         and schemaname = 'public'
         and tablename = v_table
    ) then
      execute format('alter publication supabase_realtime add table public.%I', v_table);
    end if;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Assertion
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from public.roles
     where id = 'admin' and permissions @> array['manage_checkpoint_forms']
  ) then
    raise exception 'admin does not hold manage_checkpoint_forms; nobody could build a form.';
  end if;
end $$;
