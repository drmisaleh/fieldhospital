-- Migration: 20261116100000_consent_is_a_record.sql
-- Description: Consent is a record of who agreed to what, not a tick.
--
-- 1. A tick said nothing.
--
--    consentObtained on a surgery or procedure order, consentRecorded on a
--    fluid order, one box on the WHO sign-in covering identity, site,
--    procedure and consent together: none of them said who consented, to
--    what, in which language, through which interpreter, whether it was the
--    patient or a guardian, or what they were told. And none could record a
--    refusal -- in war surgery often the more important record, a patient
--    who will not have the amputation. Those booleans are left where they
--    are and no longer mean anything; nothing is carried over from them.
--
-- 2. What the patient was told is part of the record.
--
--    consent_templates holds the explanation and the listed risks, in each
--    language a template carries. A consent keeps its own copy of the text
--    in the language it was given in (text_shown), built here from the
--    template rather than sent by the app, so the record reads the same
--    after the template is edited -- and a template that has been used is
--    not edited at all: a change is a new version.
--
-- 3. Signed on paper or on the screen.
--
--    Paper: the form is printed in the patient's language with its
--    reference, signed or thumbprinted, and photographed into the record.
--    On screen: the patient (or a witness, for a mark or a spoken consent)
--    signs on the device. Either way the evidence is files in a PRIVATE
--    bucket, stored by path, never by URL. The attachments bucket is public
--    (20260822193900) because its URLs are kept forever; a signed consent
--    form is an identity document and does not go there. The app fetches
--    the bytes with the user's session when it shows them.
--
-- 4. Append-only.
--
--    A refusal, a withdrawal, an emergency override are each a new row. A
--    withdrawal points at the consent it takes back. The only change a row
--    ever takes is the second doctor's confirmation of an emergency
--    override, after the fact (decided 2026-10-04: the operation does not
--    wait for a second doctor). Rows are written only by record_consent and
--    cosign_emergency_consent; the table has no write policy, and a guard
--    refuses any other update or delete even from a definer function.
--
--    Nothing is blocked by a missing consent yet. That is the next
--    migration, with the screens that open the consent sheet instead of
--    failing.
--
--    MHPSS consent to share a summary is not here, and stays on
--    mhpss_episodes: a chart-readable row of that kind would tell anyone
--    reading the chart that a confidential MHPSS episode exists
--    (20260922300000 section 5).
--
-- The seeded templates' wording, English and Arabic, is a starting point
-- for the clinical leads to review, not approved text.
--
-- DATABASE IMPACT
--   table  consent_templates   new; read by any active user, written with
--                              manage_consent_templates; guard: languages
--                              consistent, a used template is not edited
--   table  consents            new; chart data (view_patient_chart), written
--                              only by the functions below; guard: no update
--                              but the cosign, no delete
--   func   record_consent      new; security definer, needs record_consent
--   func   cosign_emergency_consent  new; security definer, needs
--                              cosign_emergency_consent, not the recorder
--   bucket consents            new; private; read with view_patient_chart,
--                              written with record_consent, never replaced
--   perms  record_consent, cosign_emergency_consent: admin, doctor, surgeon,
--          anesthetist and any role that places orders;
--          manage_consent_templates: admin
--   seed   five templates (EN, AR)
--   realtime  both tables join supabase_realtime
--   breaking  none; nothing existing reads or writes these

-- ---------------------------------------------------------------------------
-- 1. Templates
-- ---------------------------------------------------------------------------
create table if not exists public.consent_templates (
  id             uuid primary key default gen_random_uuid(),
  code           text not null check (code ~ '^[a-z][a-z0-9_]{0,62}$'),
  version        int not null default 1 check (version >= 1),
  kind           text not null check (kind in (
                   'surgery', 'anaesthesia', 'procedure', 'transfusion',
                   'amputation', 'photography', 'against_advice', 'other')),
  title          jsonb not null check (jsonb_typeof(title) = 'object'),
  body           jsonb not null check (jsonb_typeof(body) = 'object'),
  risks          jsonb not null default '{}'::jsonb
                 check (jsonb_typeof(risks) = 'object'),
  covers_series  boolean not null default false,
  active         boolean not null default true,
  sort_order     int not null default 0,
  created_by     uuid default auth.uid(),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  unique (code, version)
);

-- One version of a template is offered at a time.
create unique index if not exists consent_templates_one_active
  on public.consent_templates (code) where active;

comment on table public.consent_templates is
  'What a patient is told before they consent, per language: title, body '
  'and listed risks, each a {language: ...} object. A template that has '
  'been used is not edited; a change is a new version under the same code.';
comment on column public.consent_templates.risks is
  '{language: [risk, ...]}. Every language lists the same risks in the same '
  'order.';
comment on column public.consent_templates.covers_series is
  'A consent on this template covers repeated operations of its kind in the '
  'same encounter (serial debridement, re-look), until withdrawn.';

-- ---------------------------------------------------------------------------
-- 2. Consents
-- ---------------------------------------------------------------------------
create table if not exists public.consents (
  id                     uuid primary key default gen_random_uuid(),
  reference              text not null unique
                         check (reference ~ '^CN-[0-9A-Z]{6}$'),
  patient_id             uuid not null references public.patients (id),
  encounter_id           uuid not null references public.encounters (id),
  kind                   text not null check (kind in (
                           'surgery', 'anaesthesia', 'procedure', 'transfusion',
                           'amputation', 'photography', 'against_advice', 'other')),
  template_id            uuid references public.consent_templates (id),
  template_version       int,
  language               text,
  text_shown             jsonb,
  risks_discussed        text[] not null default '{}',
  other_risks            text,
  procedure_description  text not null check (btrim(procedure_description) <> ''),
  action_ids             uuid[] not null default '{}',
  covers_series          boolean not null default false,

  outcome                text not null check (outcome in (
                           'given', 'refused', 'withdrawn', 'emergency_no_consent')),
  withdraws_id           uuid references public.consents (id),

  decision_maker         text not null check (decision_maker in (
                           'patient', 'guardian', 'next_of_kin', 'none')),
  decision_maker_name    text,
  relationship           text,
  capacity_note          text,
  interpreter_name       text,

  method                 text check (method in ('paper', 'on_screen')),
  mark                   text check (mark in (
                           'signature', 'thumbprint', 'drawn_mark',
                           'verbal_witnessed', 'declined_to_sign')),
  witness_name           text,
  witness_profile_id     uuid references public.profiles (id),
  evidence               jsonb not null default '[]'::jsonb
                         check (jsonb_typeof(evidence) = 'array'),

  emergency_reason       text,

  obtained_by            uuid not null references public.profiles (id),
  obtained_by_name       text,
  obtained_at            timestamptz not null default now(),
  cosigned_by            uuid references public.profiles (id),
  cosigned_by_name       text,
  cosigned_at            timestamptz,

  -- Nobody decides in an emergency override, and somebody always does
  -- otherwise.
  constraint consents_emergency_has_no_decision_maker check (
    (outcome = 'emergency_no_consent') = (decision_maker = 'none')
  ),
  constraint consents_emergency_says_why check (
    outcome <> 'emergency_no_consent'
    or btrim(coalesce(emergency_reason, '')) <> ''
  ),
  constraint consents_only_emergencies_are_cosigned check (
    cosigned_by is null or outcome = 'emergency_no_consent'
  ),
  constraint consents_withdrawal_names_what check (
    (outcome = 'withdrawn') = (withdraws_id is not null)
  ),
  -- A consent the patient made is marked somehow; an override is not.
  constraint consents_marked check (
    outcome = 'emergency_no_consent' or (method is not null and mark is not null)
  ),
  constraint consents_thumbprint_on_paper check (
    mark is distinct from 'thumbprint' or method = 'paper'
  ),
  constraint consents_proxy_named check (
    decision_maker not in ('guardian', 'next_of_kin')
    or (btrim(coalesce(decision_maker_name, '')) <> ''
        and btrim(coalesce(relationship, '')) <> ''
        and btrim(coalesce(capacity_note, '')) <> '')
  ),
  -- A mark, a spoken consent, a refusal to sign and a refusal are only as
  -- good as the person who saw them.
  constraint consents_witnessed check (
    (coalesce(mark, '') not in ('thumbprint', 'drawn_mark', 'verbal_witnessed', 'declined_to_sign')
     and outcome <> 'refused')
    or btrim(coalesce(witness_name, '')) <> ''
  ),
  constraint consents_template_text check (
    template_id is null
    or (template_version is not null and language is not null and text_shown is not null)
  )
);

create index if not exists consents_patient_idx on public.consents (patient_id);
create index if not exists consents_encounter_idx on public.consents (encounter_id);
create index if not exists consents_actions_idx on public.consents using gin (action_ids);
create index if not exists consents_withdraws_idx on public.consents (withdraws_id)
  where withdraws_id is not null;

comment on table public.consents is
  'Consent events, append-only: given, refused, withdrawn (pointing at what '
  'it takes back), or an emergency override confirmed afterwards by a '
  'second doctor. Written only by record_consent and '
  'cosign_emergency_consent.';
comment on column public.consents.text_shown is
  '{title, body, risks} in the language used, copied from the template '
  'version when the consent was recorded.';
comment on column public.consents.evidence is
  '[{role, path, sha256, content_type}]: role is page (a photographed paper '
  'form), decision_maker, witness or interpreter (an on-screen signature). '
  'path is an object in the private consents bucket, under the patient''s '
  'id.';
comment on column public.consents.action_ids is
  'The surgery and procedure orders this consent is for.';

-- ---------------------------------------------------------------------------
-- 3. Guards
-- ---------------------------------------------------------------------------
create or replace function public.consent_templates_guard()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_lang  text;
  v_value jsonb;
  v_len   int;
  v_item  jsonb;
begin
  for v_lang, v_value in select * from jsonb_each(new.title) loop
    if v_lang !~ '^[a-z]{2}$' then
      raise exception '"%" is not a language code; use two letters, such as en or ar.', v_lang
        using errcode = '22023';
    end if;
    if jsonb_typeof(v_value) <> 'string' or btrim(v_value #>> '{}') = '' then
      raise exception 'The template''s title in % is empty.', v_lang using errcode = '22023';
    end if;
    if jsonb_typeof(new.body -> v_lang) is distinct from 'string'
       or btrim(new.body ->> v_lang) = '' then
      raise exception 'The template has a title in % but no text in it.', v_lang
        using errcode = '22023';
    end if;
  end loop;
  if new.title = '{}'::jsonb then
    raise exception 'A template needs its text in at least one language.' using errcode = '22023';
  end if;
  for v_lang in select jsonb_object_keys(new.body) loop
    if not new.title ? v_lang then
      raise exception 'The template has text in % but no title in it.', v_lang using errcode = '22023';
    end if;
  end loop;

  v_len := null;
  for v_lang, v_value in select * from jsonb_each(new.risks) loop
    if not new.title ? v_lang then
      raise exception 'The template lists risks in % but has no text in it.', v_lang
        using errcode = '22023';
    end if;
    if jsonb_typeof(v_value) <> 'array' then
      raise exception 'The risks in % are not a list.', v_lang using errcode = '22023';
    end if;
    for v_item in select * from jsonb_array_elements(v_value) loop
      if jsonb_typeof(v_item) <> 'string' or btrim(v_item #>> '{}') = '' then
        raise exception 'A risk in % is empty.', v_lang using errcode = '22023';
      end if;
    end loop;
    if v_len is not null and jsonb_array_length(v_value) <> v_len then
      raise exception 'Every language lists the same risks: % lists %, another lists %.',
        v_lang, jsonb_array_length(v_value), v_len using errcode = '22023';
    end if;
    v_len := jsonb_array_length(v_value);
  end loop;

  if tg_op = 'UPDATE' then
    new.updated_at := now();
    if (new.code, new.version, new.kind, new.title, new.body, new.risks, new.covers_series)
         is distinct from
       (old.code, old.version, old.kind, old.title, old.body, old.risks, old.covers_series)
       and exists (select 1 from public.consents c where c.template_id = old.id) then
      raise exception 'This template has been used. Save the change as a new version.'
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists consent_templates_guard on public.consent_templates;
create trigger consent_templates_guard
  before insert or update on public.consent_templates
  for each row execute function public.consent_templates_guard();

-- Even a definer function, even the service role: a consent is not
-- rewritten or removed. The one change is an override's confirmation,
-- made once.
create or replace function public.consents_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'A consent is never deleted. Record a withdrawal instead.'
      using errcode = 'P0001';
  end if;
  if old.cosigned_by is not null
     or new.cosigned_by is null
     or (to_jsonb(new) - array['cosigned_by', 'cosigned_by_name', 'cosigned_at'])
          is distinct from
        (to_jsonb(old) - array['cosigned_by', 'cosigned_by_name', 'cosigned_at']) then
    raise exception 'A consent is not changed once recorded. Record a new one.'
      using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists consents_guard on public.consents;
create trigger consents_guard
  before update or delete on public.consents
  for each row execute function public.consents_guard();

-- ---------------------------------------------------------------------------
-- 4. Permissions
--
-- Taking consent is the clinician's who will do the operation or the
-- procedure: every role that places orders, and the anaesthetist, who
-- takes the anaesthetic's own. A senior nurse who takes consent for a
-- bedside procedure is given it on the roles screen.
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['record_consent', 'cosign_emergency_consent']) as code
),
updated_at = now()
where (id in ('admin', 'anesthetist') or permissions @> array['create_clinical_plan'])
  and not permissions @> array['record_consent', 'cosign_emergency_consent'];

update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['manage_consent_templates']) as code
),
updated_at = now()
where id = 'admin'
  and not permissions @> array['manage_consent_templates'];

-- ---------------------------------------------------------------------------
-- 5. Policies
-- ---------------------------------------------------------------------------
alter table public.consent_templates enable row level security;
alter table public.consents enable row level security;

drop policy if exists consent_templates_select on public.consent_templates;
create policy consent_templates_select on public.consent_templates
  for select using (public.is_active_user());

drop policy if exists consent_templates_insert on public.consent_templates;
create policy consent_templates_insert on public.consent_templates
  for insert with check (public.has_permission('manage_consent_templates'));

drop policy if exists consent_templates_update on public.consent_templates;
create policy consent_templates_update on public.consent_templates
  for update using (public.has_permission('manage_consent_templates'))
  with check (public.has_permission('manage_consent_templates'));

drop policy if exists consents_select on public.consents;
create policy consents_select on public.consents
  for select using (
    public.is_active_user() and public.has_permission('view_patient_chart')
  );

grant select, insert, update on public.consent_templates to authenticated;
grant select on public.consents to authenticated;

-- ---------------------------------------------------------------------------
-- 6. The private bucket
--
-- Objects live under <patient id>/. Read with the chart permission, written
-- with record_consent, and never replaced or removed: there is no update or
-- delete policy, so an upload cannot overwrite a form already filed.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'consents', 'consents', false, 10485760,
  array['image/png', 'image/jpeg', 'image/webp', 'application/pdf']
)
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists consents_objects_select on storage.objects;
create policy consents_objects_select on storage.objects for select
  using (
    bucket_id = 'consents'
    and public.is_active_user()
    and public.has_permission('view_patient_chart')
  );

drop policy if exists consents_objects_insert on storage.objects;
create policy consents_objects_insert on storage.objects for insert
  with check (
    bucket_id = 'consents'
    and public.is_active_user()
    and public.has_permission('record_consent')
  );

-- ---------------------------------------------------------------------------
-- 7. Recording a consent
--
-- p_consent carries what the clinician entered:
--   reference, encounter_id, template_id, language, outcome, withdraws_id,
--   kind (an override without a template only), procedure_description,
--   action_ids, risks_discussed, other_risks, decision_maker,
--   decision_maker_name, relationship, capacity_note, interpreter_name,
--   method, mark, witness_name, witness_profile_id, evidence,
--   emergency_reason.
-- Who, when, the patient and the text shown are the function's.
-- ---------------------------------------------------------------------------
create or replace function public.record_consent(p_consent jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid        uuid := auth.uid();
  v_c          jsonb := coalesce(p_consent, '{}'::jsonb);
  v_patient    uuid;
  v_encounter  uuid;
  v_outcome    text := nullif(btrim(coalesce(v_c ->> 'outcome', '')), '');
  v_template   public.consent_templates%rowtype;
  v_prior      public.consents%rowtype;
  v_lang       text := nullif(btrim(coalesce(v_c ->> 'language', '')), '');
  v_kind       text;
  v_text       jsonb;
  v_listed     text[];
  v_risks      text[] := '{}';
  v_actions    uuid[] := '{}';
  v_action     uuid;
  v_category   text;
  v_evidence   jsonb := coalesce(v_c -> 'evidence', '[]'::jsonb);
  v_item       jsonb;
  v_roles      text[] := '{}';
  v_method     text := nullif(btrim(coalesce(v_c ->> 'method', '')), '');
  v_mark       text := nullif(btrim(coalesce(v_c ->> 'mark', '')), '');
  v_desc       text := nullif(btrim(coalesce(v_c ->> 'procedure_description', '')), '');
  v_witness_id uuid := nullif(v_c ->> 'witness_profile_id', '')::uuid;
  v_name       text;
  v_id         uuid;
begin
  if v_uid is null then
    raise exception 'Sign in to record a consent.' using errcode = '42501';
  end if;
  if not public.has_permission('record_consent') then
    raise exception 'Your role may not record consent.' using errcode = '42501';
  end if;

  select id, patient_id into v_encounter, v_patient
    from public.encounters where id = nullif(v_c ->> 'encounter_id', '')::uuid;
  if v_encounter is null then
    raise exception 'The encounter was not found.' using errcode = 'P0002';
  end if;

  if v_outcome is null
     or v_outcome not in ('given', 'refused', 'withdrawn', 'emergency_no_consent') then
    raise exception 'Say whether consent was given, refused or withdrawn.' using errcode = '22023';
  end if;

  -- What is consented to: a withdrawal takes it from the consent it takes
  -- back; anything else from the template, in the language used.
  if v_outcome = 'withdrawn' then
    select * into v_prior from public.consents
     where id = nullif(v_c ->> 'withdraws_id', '')::uuid;
    if not found or v_prior.patient_id <> v_patient then
      raise exception 'The consent being withdrawn was not found for this patient.'
        using errcode = 'P0002';
    end if;
    if v_prior.outcome not in ('given', 'emergency_no_consent') then
      raise exception 'Only a consent that was given can be withdrawn.' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.consents where withdraws_id = v_prior.id) then
      raise exception 'That consent has already been withdrawn.' using errcode = 'P0001';
    end if;
    v_kind := v_prior.kind;
    v_template.id := v_prior.template_id;
    v_template.version := v_prior.template_version;
    v_lang := v_prior.language;
    v_text := v_prior.text_shown;
    v_desc := v_prior.procedure_description;
    v_actions := v_prior.action_ids;
    v_template.covers_series := v_prior.covers_series;
  else
    if nullif(v_c ->> 'template_id', '') is not null then
      select * into v_template from public.consent_templates
       where id = (v_c ->> 'template_id')::uuid;
      if not found then
        raise exception 'The consent form was not found.' using errcode = 'P0002';
      end if;
      if not v_template.active then
        raise exception 'The form "%" has been replaced; use the current version.',
          coalesce(v_template.title ->> 'en', v_template.code) using errcode = 'P0001';
      end if;
      if v_lang is null or not v_template.title ? v_lang then
        raise exception 'The form "%" has no text in that language.',
          coalesce(v_template.title ->> 'en', v_template.code) using errcode = '22023';
      end if;
      v_kind := v_template.kind;
      v_text := jsonb_build_object(
        'title', v_template.title -> v_lang,
        'body',  v_template.body -> v_lang,
        'risks', coalesce(v_template.risks -> v_lang, '[]'::jsonb)
      );
      v_listed := array(select jsonb_array_elements_text(v_text -> 'risks'));
      if jsonb_typeof(v_c -> 'risks_discussed') = 'array' then
        v_risks := array(select jsonb_array_elements_text(v_c -> 'risks_discussed'));
      end if;
      if exists (select 1 from unnest(v_risks) r where not r = any (v_listed)) then
        raise exception 'A risk ticked as discussed is not one the form lists.'
          using errcode = '22023';
      end if;
    elsif v_outcome = 'emergency_no_consent' then
      v_kind := nullif(btrim(coalesce(v_c ->> 'kind', '')), '');
      v_lang := null;
    else
      raise exception 'Choose the consent form that was explained.' using errcode = '22023';
    end if;

    if jsonb_typeof(v_c -> 'action_ids') = 'array' then
      v_actions := array(
        select distinct a::uuid from jsonb_array_elements_text(v_c -> 'action_ids') a
      );
    end if;
    foreach v_action in array v_actions loop
      select category::text into v_category from public.actions
       where id = v_action and encounter_id = v_encounter;
      if v_category is null then
        raise exception 'An order this consent is for is not on this encounter.'
          using errcode = '22023';
      end if;
      if v_category not in ('surgery', 'procedure') then
        raise exception 'Consent is linked to an operation or a procedure, not a % order.',
          v_category using errcode = '22023';
      end if;
    end loop;
  end if;

  if v_desc is null then
    raise exception 'Say what is consented to, e.g. "Right below-knee amputation".'
      using errcode = '22023';
  end if;

  -- The evidence: files in the private bucket, under this patient, already
  -- uploaded. A record never points at a file that is not there.
  if jsonb_typeof(v_evidence) <> 'array' then
    raise exception 'The signatures and photographs were not sent as a list.' using errcode = '22023';
  end if;
  for v_item in select * from jsonb_array_elements(v_evidence) loop
    if jsonb_typeof(v_item) <> 'object'
       or coalesce(v_item ->> 'role', '') not in ('page', 'decision_maker', 'witness', 'interpreter')
       or coalesce(v_item ->> 'sha256', '') !~ '^[0-9a-f]{64}$' then
      raise exception 'A signature or photograph is not described properly.' using errcode = '22023';
    end if;
    if coalesce(v_item ->> 'path', '') not like v_patient::text || '/%' then
      raise exception 'A signature or photograph is filed under another patient.'
        using errcode = '22023';
    end if;
    if not exists (
      select 1 from storage.objects
       where bucket_id = 'consents' and name = v_item ->> 'path'
    ) then
      raise exception 'A signature or photograph did not finish uploading. Try again.'
        using errcode = 'P0001';
    end if;
    v_roles := v_roles || (v_item ->> 'role');
  end loop;

  if v_outcome = 'emergency_no_consent' then
    if v_method is not null or v_mark is not null or v_roles <> '{}' then
      raise exception 'An emergency override is not signed by the patient.' using errcode = '22023';
    end if;
  elsif v_method = 'paper' then
    if not 'page' = any (v_roles) then
      raise exception 'Photograph the signed form before saving.' using errcode = 'P0001';
    end if;
  elsif v_method = 'on_screen' then
    if v_mark in ('signature', 'drawn_mark') and not 'decision_maker' = any (v_roles) then
      raise exception 'The patient or the person deciding for them signs on the screen.'
        using errcode = 'P0001';
    end if;
    if v_mark in ('verbal_witnessed', 'declined_to_sign') and not 'witness' = any (v_roles) then
      raise exception 'The witness signs on the screen.' using errcode = 'P0001';
    end if;
  end if;

  if v_witness_id is not null
     and not exists (select 1 from public.profiles where id = v_witness_id) then
    raise exception 'The witness named is not a member of staff.' using errcode = '22023';
  end if;

  select name into v_name from public.profiles where id = v_uid;

  begin
    insert into public.consents (
      reference, patient_id, encounter_id, kind,
      template_id, template_version, language, text_shown,
      risks_discussed, other_risks, procedure_description, action_ids, covers_series,
      outcome, withdraws_id,
      decision_maker, decision_maker_name, relationship, capacity_note, interpreter_name,
      method, mark, witness_name, witness_profile_id, evidence,
      emergency_reason, obtained_by, obtained_by_name, obtained_at
    ) values (
      upper(btrim(coalesce(v_c ->> 'reference', ''))), v_patient, v_encounter,
      coalesce(v_kind, ''),
      v_template.id, v_template.version, v_lang, v_text,
      v_risks, nullif(btrim(coalesce(v_c ->> 'other_risks', '')), ''), v_desc, v_actions,
      coalesce(v_template.covers_series, false),
      v_outcome, case when v_outcome = 'withdrawn' then v_prior.id end,
      coalesce(nullif(btrim(coalesce(v_c ->> 'decision_maker', '')), ''), ''),
      nullif(btrim(coalesce(v_c ->> 'decision_maker_name', '')), ''),
      nullif(btrim(coalesce(v_c ->> 'relationship', '')), ''),
      nullif(btrim(coalesce(v_c ->> 'capacity_note', '')), ''),
      nullif(btrim(coalesce(v_c ->> 'interpreter_name', '')), ''),
      v_method, v_mark,
      nullif(btrim(coalesce(v_c ->> 'witness_name', '')), ''),
      v_witness_id, v_evidence,
      nullif(btrim(coalesce(v_c ->> 'emergency_reason', '')), ''),
      v_uid, v_name, now()
    )
    returning id into v_id;
  exception
    when unique_violation then
      raise exception 'The reference % is already used. Print a new form.',
        upper(btrim(coalesce(v_c ->> 'reference', ''))) using errcode = '23505';
    when check_violation then
      raise exception '%', case
        when sqlerrm like '%reference%' then 'The consent reference is not valid.'
        when sqlerrm like '%consents_kind_check%' then 'Say what kind of consent this is.'
        when sqlerrm like '%decision_maker_check%' or sqlerrm like '%emergency_has_no_decision_maker%'
          then 'Say who made the decision: the patient, a guardian or the next of kin.'
        when sqlerrm like '%emergency_says_why%' then 'Say why the operation could not wait for consent.'
        when sqlerrm like '%consents_marked%' or sqlerrm like '%method_check%' or sqlerrm like '%mark_check%'
          then 'Say how the consent was signed.'
        when sqlerrm like '%thumbprint_on_paper%' then 'A thumbprint is taken on the paper form.'
        when sqlerrm like '%proxy_named%'
          then 'Name the person deciding, their relationship to the patient, and why the patient could not decide.'
        when sqlerrm like '%witnessed%' then 'Name the witness.'
        else sqlerrm
      end using errcode = '22023';
  end;
  return v_id;
end;
$$;

comment on function public.record_consent(jsonb) is
  'Records a consent given, refused or withdrawn, or an emergency override: '
  'checks it against its template and its evidence in the consents bucket, '
  'copies the text shown, and stamps who and when. Needs record_consent.';

revoke execute on function public.record_consent(jsonb) from public, anon;
grant execute on function public.record_consent(jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 8. Confirming an emergency override
-- ---------------------------------------------------------------------------
create or replace function public.cosign_emergency_consent(p_consent_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid  uuid := auth.uid();
  v_row  public.consents%rowtype;
  v_name text;
begin
  if v_uid is null then
    raise exception 'Sign in to confirm an emergency override.' using errcode = '42501';
  end if;
  if not public.has_permission('cosign_emergency_consent') then
    raise exception 'Your role may not confirm an emergency override.' using errcode = '42501';
  end if;
  select * into v_row from public.consents where id = p_consent_id for update;
  if not found then
    raise exception 'The override was not found.' using errcode = 'P0002';
  end if;
  if v_row.outcome <> 'emergency_no_consent' then
    raise exception 'Only an emergency override is confirmed by a second doctor.'
      using errcode = 'P0001';
  end if;
  if v_row.cosigned_by is not null then
    raise exception 'This override has already been confirmed.' using errcode = 'P0001';
  end if;
  if v_row.obtained_by = v_uid then
    raise exception 'A second doctor confirms the override, not the one who recorded it.'
      using errcode = 'P0001';
  end if;
  select name into v_name from public.profiles where id = v_uid;
  update public.consents
     set cosigned_by = v_uid, cosigned_by_name = v_name, cosigned_at = now()
   where id = p_consent_id;
end;
$$;

comment on function public.cosign_emergency_consent(uuid) is
  'A second doctor confirms an emergency override, after the fact. Not the '
  'doctor who recorded it. Needs cosign_emergency_consent.';

revoke execute on function public.cosign_emergency_consent(uuid) from public, anon;
grant execute on function public.cosign_emergency_consent(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 9. Starting templates
--
-- Wording for the clinical leads to review. Each lists its risks in the
-- same order in both languages.
-- ---------------------------------------------------------------------------
insert into public.consent_templates (code, version, kind, title, body, risks, covers_series, sort_order)
values
(
  'surgery_general', 1, 'surgery',
  jsonb_build_object(
    'en', 'Consent for surgery',
    'ar', 'الموافقة على العملية الجراحية'),
  jsonb_build_object(
    'en', E'I have been told, in a language I understand, what operation is proposed, why it is needed, and what is likely to happen if I do not have it.\n\nI understand that during the operation the surgeon may find something unexpected. If so, the team may do what is necessary to save my life or prevent serious harm, and will explain it to me afterwards.\n\nI understand that I may need a blood transfusion during or after the operation.\n\nI have been able to ask questions, and they have been answered. I understand that I can change my mind at any time before the operation.',
    'ar', E'شُرح لي، بلغة أفهمها، ما هي العملية المقترحة، ولماذا هي ضرورية، وما الذي قد يحدث إذا لم أُجرِها.\n\nأفهم أن الجرّاح قد يجد أثناء العملية أمراً غير متوقع. وفي هذه الحالة قد يقوم الفريق بما هو ضروري لإنقاذ حياتي أو لمنع ضرر جسيم، وسيشرح لي ذلك بعد العملية.\n\nأفهم أنني قد أحتاج إلى نقل دم أثناء العملية أو بعدها.\n\nأُتيحت لي فرصة طرح الأسئلة، وتمت الإجابة عليها. وأفهم أنه يمكنني تغيير رأيي في أي وقت قبل العملية.'),
  jsonb_build_object(
    'en', jsonb_build_array('Bleeding', 'Infection of the wound', 'Damage to nearby organs, nerves or blood vessels', 'Blood clots', 'Needing another operation', 'Risks of the anaesthetic', 'Death (rare)'),
    'ar', jsonb_build_array('نزيف', 'التهاب الجرح', 'إصابة الأعضاء أو الأعصاب أو الأوعية الدموية المجاورة', 'جلطات دموية', 'الحاجة إلى عملية أخرى', 'مخاطر التخدير', 'الوفاة (نادراً)')),
  false, 10
),
(
  'wound_series', 1, 'surgery',
  jsonb_build_object(
    'en', 'Consent for repeated wound surgery',
    'ar', 'الموافقة على عمليات الجرح المتكررة'),
  jsonb_build_object(
    'en', E'I have been told that my wound will need to be cleaned and examined in the operating theatre more than once, under anaesthesia, until it is ready to be closed.\n\nThis consent covers those repeated operations during this stay in hospital. The team will tell me before each one.\n\nI understand that I can withdraw this consent at any time, and that the team will then ask me again before any further operation.',
    'ar', E'شُرح لي أن جرحي سيحتاج إلى التنظيف والفحص في غرفة العمليات أكثر من مرة، تحت التخدير، حتى يصبح جاهزاً للإغلاق.\n\nتشمل هذه الموافقة تلك العمليات المتكررة خلال فترة إقامتي الحالية في المستشفى. وسيُعلمني الفريق قبل كل عملية.\n\nأفهم أنه يمكنني سحب هذه الموافقة في أي وقت، وعندها سيطلب الفريق موافقتي مجدداً قبل أي عملية أخرى.'),
  jsonb_build_object(
    'en', jsonb_build_array('Bleeding', 'Infection', 'Needing more operations than expected', 'Risks of repeated anaesthetics', 'Loss of tissue, or of the limb, if the wound does not heal'),
    'ar', jsonb_build_array('نزيف', 'التهاب', 'الحاجة إلى عمليات أكثر من المتوقع', 'مخاطر التخدير المتكرر', 'فقدان جزء من الأنسجة أو الطرف إذا لم يلتئم الجرح')),
  true, 20
),
(
  'amputation', 1, 'amputation',
  jsonb_build_object(
    'en', 'Consent for amputation',
    'ar', 'الموافقة على بتر طرف'),
  jsonb_build_object(
    'en', E'I have been told why the team recommends removing part of my limb, which part and at what level, what other options there are, and why they are not advised.\n\nI understand that the level may need to change during the operation to remove all damaged or infected tissue, and that a further operation may be needed.\n\nI have been told about rehabilitation and about an artificial limb.\n\nI have been able to ask questions, and I understand that I can change my mind at any time before the operation.',
    'ar', E'شُرح لي لماذا يوصي الفريق بإزالة جزء من طرفي، وأي جزء وعلى أي مستوى، وما هي الخيارات الأخرى، ولماذا لا يُنصح بها.\n\nأفهم أن مستوى البتر قد يتغير أثناء العملية لإزالة كل الأنسجة المتضررة أو الملتهبة، وأنه قد تلزم عملية أخرى.\n\nوشُرح لي أمر إعادة التأهيل والطرف الاصطناعي.\n\nأُتيحت لي فرصة طرح الأسئلة، وأفهم أنه يمكنني تغيير رأيي في أي وقت قبل العملية.'),
  jsonb_build_object(
    'en', jsonb_build_array('Bleeding', 'Infection', 'The wound may not heal, and further surgery may be needed', 'Pain, including pain felt in the missing part of the limb', 'Blood clots', 'Risks of the anaesthetic'),
    'ar', jsonb_build_array('نزيف', 'التهاب', 'قد لا يلتئم الجرح وقد تلزم جراحة أخرى', 'ألم، بما في ذلك ألم يُحسّ به في الجزء المفقود من الطرف', 'جلطات دموية', 'مخاطر التخدير')),
  false, 30
),
(
  'anaesthesia', 1, 'anaesthesia',
  jsonb_build_object(
    'en', 'Consent for anaesthesia',
    'ar', 'الموافقة على التخدير'),
  jsonb_build_object(
    'en', E'I have been told which kind of anaesthetic is planned (general, spinal, or a nerve block), and that the anaesthetist may need to change it during the operation for my safety.\n\nI have told the team about my medicines, my allergies, and when I last ate or drank.\n\nI have been able to ask questions.',
    'ar', E'شُرح لي نوع التخدير المخطط له (تخدير عام، أو تخدير نصفي، أو تخدير موضعي للأعصاب)، وأن طبيب التخدير قد يحتاج إلى تغييره أثناء العملية حفاظاً على سلامتي.\n\nوقد أخبرت الفريق بالأدوية التي أتناولها وبالحساسية لديّ وبآخر مرة أكلت أو شربت فيها.\n\nأُتيحت لي فرصة طرح الأسئلة.'),
  jsonb_build_object(
    'en', jsonb_build_array('Nausea and vomiting', 'Sore throat', 'Damage to teeth', 'Headache after a spinal anaesthetic', 'Allergic reaction to a medicine', 'Breathing or heart problems (rare)', 'Awareness during the anaesthetic (rare)'),
    'ar', jsonb_build_array('غثيان وقيء', 'التهاب الحلق', 'إصابة الأسنان', 'صداع بعد التخدير النصفي', 'رد فعل تحسسي لدواء', 'مشاكل في التنفس أو القلب (نادراً)', 'الوعي أثناء التخدير (نادراً)')),
  false, 40
),
(
  'procedure_general', 1, 'procedure',
  jsonb_build_object(
    'en', 'Consent for a procedure',
    'ar', 'الموافقة على إجراء طبي'),
  jsonb_build_object(
    'en', E'I have been told what procedure is proposed, why it is needed, what it involves, and what other options there are.\n\nI have been able to ask questions, and I understand that I can change my mind at any time before it is done.',
    'ar', E'شُرح لي ما هو الإجراء المقترح، ولماذا هو ضروري، وما الذي يتضمنه، وما هي الخيارات الأخرى.\n\nأُتيحت لي فرصة طرح الأسئلة، وأفهم أنه يمكنني تغيير رأيي في أي وقت قبل إجرائه.'),
  jsonb_build_object(
    'en', jsonb_build_array('Pain', 'Bleeding', 'Infection', 'The procedure may not succeed and may need to be repeated'),
    'ar', jsonb_build_array('ألم', 'نزيف', 'التهاب', 'قد لا ينجح الإجراء وقد يلزم تكراره')),
  false, 50
)
on conflict (code, version) do nothing;

-- ---------------------------------------------------------------------------
-- 10. Realtime
-- ---------------------------------------------------------------------------
do $$
declare
  v_table text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    return;
  end if;
  foreach v_table in array array['consent_templates', 'consents'] loop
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
-- 11. Assertions
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (
    select 1 from public.roles
     where (id in ('admin', 'anesthetist') or permissions @> array['create_clinical_plan'])
       and not permissions @> array['record_consent', 'cosign_emergency_consent']
  ) then
    raise exception 'A role that operates or places orders cannot record consent.';
  end if;
  if not exists (
    select 1 from public.roles
     where id = 'admin' and permissions @> array['manage_consent_templates']
  ) then
    raise exception 'admin does not hold manage_consent_templates.';
  end if;
  if (select public from storage.buckets where id = 'consents') is distinct from false then
    raise exception 'The consents bucket must be private.';
  end if;
end $$;
