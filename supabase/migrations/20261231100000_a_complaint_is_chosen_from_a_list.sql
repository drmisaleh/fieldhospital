-- Migration: 20261231100000_a_complaint_is_chosen_from_a_list.sql
-- Description: Why a patient came is chosen from a list the facility keeps,
-- and a complaint can bring the clinical modules it needs
-- (docs/presenting-complaints-design.md).
--
-- The ER desk took the chief complaint as free text (20261222200006). The
-- board could show it, but nothing could count it, nothing could act on it,
-- and "GSW", "gun shot" and "bullet wound L leg" were three complaints.
--
-- 1. presenting_complaints is the list: a code that never changes, a name
--    the facility may edit, the group it is shown under, whether it is a
--    complaint or a planned visit's purpose, and the services that offer it.
--    A row is retired, never deleted: visits name it by code. A confidential
--    complaint (sexual violence) is never written into the visit's public
--    line, which every bench that names the patient can read.
--
-- 2. presenting_complaint_modules says what a complaint brings: 'attach'
--    puts the module on the chart when the visit is registered, 'offer'
--    makes it a suggestion the clinician accepts. MHPSS is only ever
--    offered: a chart sprouting a counselling tab because of what was typed
--    at the desk would be the app deciding, in front of whoever holds the
--    tablet, that this patient needs a counsellor.
--
-- 3. encounter_complaints holds a visit's complaints in order, the first the
--    main one. A row is a coded complaint with optional detail ("L thigh,
--    2 h ago"), or free text alone for a complaint the list does not have:
--    registration never waits on the list. Read with the chart permission,
--    like the rest of the chart; written only through the registration and
--    correction functions (phases 3 and 4). encounters.chief_complaint stays
--    the visit's one-line summary, so the board and its search are unchanged.
--
-- 4. Every edit to the list, and to what a complaint brings, is written to
--    audit_events by the database, not by the app.
--
-- DATABASE IMPACT
--   table   presenting_complaints          new; 187 seeded rows
--   table   presenting_complaint_modules   new; 28 seeded rows
--   table   encounter_complaints           new; empty
--   func    presenting_complaints_guard    trigger; code immutable, no delete,
--                                          stamps updated_at/updated_by
--   func    presenting_complaints_audit    trigger, definer; audit_events
--   func    presenting_complaint_modules_audit  trigger, definer; audit_events
--   RLS     lists: read by active users, written with configure_facility;
--           encounter_complaints: read with view_patient_chart, no writes
--   realtime  all three published
--   breaking  none

-- ---------------------------------------------------------------------------
-- 1. The list
-- ---------------------------------------------------------------------------
create table if not exists public.presenting_complaints (
  code          text primary key,
  name          text not null,
  name_ar       text,
  search_terms  text[] not null default '{}',
  group_name    text not null,
  kind          text not null default 'complaint',
  services      text[] not null default array['er', 'opd'],
  confidential  boolean not null default false,
  sort_order    int not null default 0,
  is_active     boolean not null default true,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  updated_by    uuid,

  constraint presenting_complaints_code_format
    check (code ~ '^[A-Z][A-Z0-9_]{1,39}$'),
  constraint presenting_complaints_name_present
    check (length(trim(name)) > 0),
  constraint presenting_complaints_group_present
    check (length(trim(group_name)) > 0),
  constraint presenting_complaints_kind_known
    check (kind in ('complaint', 'purpose')),
  constraint presenting_complaints_services_known
    check (services <@ array['er', 'opd', 'admission']
           and cardinality(services) > 0)
);

comment on table public.presenting_complaints is
  'Why a patient comes: the complaints and visit purposes a visit is '
  'registered with. Retired, never deleted.';
comment on column public.presenting_complaints.code is
  'What a visit stores. Never changes.';
comment on column public.presenting_complaints.kind is
  'complaint: what brought the patient; purpose: what a planned visit is for.';
comment on column public.presenting_complaints.services is
  'Where it is offered: er, opd, admission.';
comment on column public.presenting_complaints.confidential is
  'Never written into encounters.chief_complaint; boards show it as '
  '"Confidential complaint".';

create index if not exists presenting_complaints_group_idx
  on public.presenting_complaints (group_name, sort_order);

-- ---------------------------------------------------------------------------
-- 2. What a complaint brings
-- ---------------------------------------------------------------------------
create table if not exists public.presenting_complaint_modules (
  complaint_code  text not null
    references public.presenting_complaints (code) on delete cascade,
  module_key      text not null
    references public.clinical_modules (key),
  mode            text not null default 'attach',
  primary key (complaint_code, module_key),

  constraint presenting_complaint_modules_mode_known
    check (mode in ('attach', 'offer')),
  constraint presenting_complaint_modules_mhpss_is_offered
    check (module_key <> 'mhpss' or mode = 'offer')
);

comment on table public.presenting_complaint_modules is
  'The clinical modules a complaint brings to a visit: attach puts it on the '
  'chart at registration, offer suggests it. MHPSS is only ever offered.';

create index if not exists presenting_complaint_modules_module_idx
  on public.presenting_complaint_modules (module_key);

-- ---------------------------------------------------------------------------
-- 3. A visit's complaints
-- ---------------------------------------------------------------------------
create table if not exists public.encounter_complaints (
  id              uuid primary key default gen_random_uuid(),
  encounter_id    uuid not null
    references public.encounters (id) on delete cascade,
  complaint_code  text
    references public.presenting_complaints (code),
  detail          text,
  position        smallint not null default 0,
  created_at      timestamptz not null default now(),
  created_by      uuid,

  constraint encounter_complaints_coded_or_described
    check (complaint_code is not null or length(trim(coalesce(detail, ''))) > 0),
  constraint encounter_complaints_position_non_negative
    check (position >= 0),
  constraint encounter_complaints_one_place
    unique (encounter_id, position),
  constraint encounter_complaints_once
    unique (encounter_id, complaint_code)
);

comment on table public.encounter_complaints is
  'A visit''s complaints in order, position 0 the main one: a coded '
  'complaint with optional detail, or free text alone.';

create index if not exists encounter_complaints_code_idx
  on public.encounter_complaints (complaint_code)
  where complaint_code is not null;

-- ---------------------------------------------------------------------------
-- 4. The guard
-- ---------------------------------------------------------------------------
create or replace function public.presenting_complaints_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'A complaint is retired, never deleted: visits name % by code.', old.code
      using errcode = '23503';
  end if;

  if tg_op = 'UPDATE' then
    if new.code is distinct from old.code then
      raise exception 'A complaint''s code never changes (% -> %).', old.code, new.code
        using errcode = '23514';
    end if;
    new.created_at := old.created_at;
  end if;

  new.name := trim(new.name);
  new.group_name := trim(new.group_name);
  new.name_ar := nullif(trim(coalesce(new.name_ar, '')), '');
  new.search_terms := coalesce((
    select array_agg(distinct t order by t)
      from unnest(new.search_terms) raw, lateral (select trim(raw) as t) x
     where t <> ''
  ), '{}');
  new.updated_at := now();
  new.updated_by := auth.uid();
  return new;
end;
$$;

drop trigger if exists presenting_complaints_guard on public.presenting_complaints;
create trigger presenting_complaints_guard
  before insert or update or delete on public.presenting_complaints
  for each row execute function public.presenting_complaints_guard();

-- ---------------------------------------------------------------------------
-- 5. The audit trail
--
-- Written here so an edit cannot skip it. The seed below runs with no user
-- and is not audited: the migration is its record.
-- ---------------------------------------------------------------------------
create or replace function public.presenting_complaints_audit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid     uuid := auth.uid();
  v_name    text;
  v_changes jsonb;
begin
  if v_uid is null then
    return null;
  end if;

  if tg_op = 'INSERT' then
    v_changes := jsonb_build_object('name', jsonb_build_object('from', null, 'to', new.name));
  else
    select jsonb_object_agg(n.key, jsonb_build_object('from', o.value, 'to', n.value))
      into v_changes
      from jsonb_each(to_jsonb(new)) n
      join jsonb_each(to_jsonb(old)) o using (key)
     where n.key not in ('updated_at', 'updated_by', 'created_at')
       and n.value is distinct from o.value;
    if v_changes is null then
      return null;
    end if;
  end if;

  select name into v_name from public.profiles where id = v_uid;

  insert into public.audit_events
    (entity_type, entity_id, event_id, occurred_at, user_id, user_name,
     action, reason, changes)
  values
    ('presenting_complaints', new.code, 'complaint_' || gen_random_uuid()::text, now(),
     v_uid::text, coalesce(v_name, ''),
     case
       when tg_op = 'INSERT' then 'create'
       when new.is_active is distinct from old.is_active
         then case when new.is_active then 'restore' else 'retire' end
       else 'update'
     end,
     null, v_changes);
  return null;
end;
$$;

drop trigger if exists presenting_complaints_audit on public.presenting_complaints;
create trigger presenting_complaints_audit
  after insert or update on public.presenting_complaints
  for each row execute function public.presenting_complaints_audit();

create or replace function public.presenting_complaint_modules_audit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid    uuid := auth.uid();
  v_name   text;
  v_code   text := coalesce(new.complaint_code, old.complaint_code);
  v_module text;
  v_reason text;
begin
  if v_uid is null then
    return null;
  end if;

  select coalesce(m.name, coalesce(new.module_key, old.module_key)) into v_module
    from (select 1) one
    left join public.clinical_modules m on m.key = coalesce(new.module_key, old.module_key);

  v_reason := case tg_op
    when 'INSERT' then v_module || ': ' || new.mode
    when 'DELETE' then v_module || ' no longer brought'
    else v_module || ': ' || old.mode || ' -> ' || new.mode
  end;

  select name into v_name from public.profiles where id = v_uid;

  insert into public.audit_events
    (entity_type, entity_id, event_id, occurred_at, user_id, user_name,
     action, reason, changes)
  values
    ('presenting_complaints', v_code, 'complaint_module_' || gen_random_uuid()::text, now(),
     v_uid::text, coalesce(v_name, ''), 'modules', v_reason,
     jsonb_build_object(coalesce(new.module_key, old.module_key),
       jsonb_build_object('from', old.mode, 'to', new.mode)));
  return null;
end;
$$;

drop trigger if exists presenting_complaint_modules_audit on public.presenting_complaint_modules;
create trigger presenting_complaint_modules_audit
  after insert or update or delete on public.presenting_complaint_modules
  for each row execute function public.presenting_complaint_modules_audit();

revoke execute on function public.presenting_complaints_guard() from public, anon;
revoke execute on function public.presenting_complaints_audit() from public, anon, authenticated;
revoke execute on function public.presenting_complaint_modules_audit() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. Row level security
--
-- The lists: read by anyone at work, written by whoever configures the
-- facility. A complaint has no delete policy (the guard refuses one); a
-- mapping is deleted when a complaint stops bringing a module.
--
-- A visit's complaints are the chart: read with view_patient_chart. No
-- write policy: they are written by the registration and correction
-- functions, which check the caller themselves.
-- ---------------------------------------------------------------------------
alter table public.presenting_complaints enable row level security;
alter table public.presenting_complaint_modules enable row level security;
alter table public.encounter_complaints enable row level security;

drop policy if exists presenting_complaints_select on public.presenting_complaints;
create policy presenting_complaints_select on public.presenting_complaints
  for select using ((select public.is_active_user()));

drop policy if exists presenting_complaints_insert on public.presenting_complaints;
create policy presenting_complaints_insert on public.presenting_complaints
  for insert with check ((select public.has_permission('configure_facility')));

drop policy if exists presenting_complaints_update on public.presenting_complaints;
create policy presenting_complaints_update on public.presenting_complaints
  for update using ((select public.has_permission('configure_facility')))
  with check ((select public.has_permission('configure_facility')));

drop policy if exists presenting_complaint_modules_select on public.presenting_complaint_modules;
create policy presenting_complaint_modules_select on public.presenting_complaint_modules
  for select using ((select public.is_active_user()));

drop policy if exists presenting_complaint_modules_write on public.presenting_complaint_modules;
create policy presenting_complaint_modules_write on public.presenting_complaint_modules
  for all using ((select public.has_permission('configure_facility')))
  with check ((select public.has_permission('configure_facility')));

drop policy if exists encounter_complaints_select on public.encounter_complaints;
create policy encounter_complaints_select on public.encounter_complaints
  for select using (
    (select public.is_active_user())
    and (select public.has_permission('view_patient_chart'))
  );

grant select, insert, update on public.presenting_complaints to authenticated;
grant select, insert, update, delete on public.presenting_complaint_modules to authenticated;
grant select on public.encounter_complaints to authenticated;
revoke all on public.presenting_complaints, public.presenting_complaint_modules,
  public.encounter_complaints from anon;

-- ---------------------------------------------------------------------------
-- 7. The list as the facility starts with it
--
-- From complaints.json, with the design doc's corrections: systemic
-- complaints moved out of MSK_ codes into SYS_, newborn and feeding into
-- PAED_, OBS_ANC dropped for PURP_ANC_FU, and four added (anaphylaxis,
-- cardiac arrest, landmine injury, sexual violence). Purposes are for
-- planned visits, so OPD only. A re-run adds what is missing and leaves an
-- administrator's edits alone.
-- ---------------------------------------------------------------------------
insert into public.presenting_complaints
  (code, name, group_name, kind, services, search_terms, confidential, sort_order)
values
  ('PURP_DSG', 'Wound dressing', 'Visit purpose', 'purpose', array['opd'], '{}', false, 10),
  ('PURP_SUT', 'Suture or stitch removal', 'Visit purpose', 'purpose', array['opd'], '{}', false, 20),
  ('PURP_CAST', 'Cast application / change / removal', 'Visit purpose', 'purpose', array['opd'], '{}', false, 30),
  ('PURP_EXFIX', 'External fixator insertion / removal / pin-site care', 'Visit purpose', 'purpose', array['opd'], '{}', false, 40),
  ('PURP_CATH', 'Urinary catheter insertion / change / removal', 'Visit purpose', 'purpose', array['opd'], '{}', false, 50),
  ('PURP_PREOP', 'Pre-operative assessment', 'Visit purpose', 'purpose', array['opd'], '{}', false, 60),
  ('PURP_POSTOP', 'Post-operative / surgical site review', 'Visit purpose', 'purpose', array['opd'], '{}', false, 70),
  ('PURP_CHRONIC', 'Chronic disease follow-up (DM / HTN)', 'Visit purpose', 'purpose', array['opd'], '{}', false, 80),
  ('PURP_MED', 'Medication administration or refill', 'Visit purpose', 'purpose', array['opd'], '{}', false, 90),
  ('PURP_LAB', 'Lab test follow-up', 'Visit purpose', 'purpose', array['opd'], '{}', false, 100),
  ('PURP_TRANSF', 'Blood transfusion', 'Visit purpose', 'purpose', array['opd'], '{}', false, 110),
  ('PURP_NEB', 'Nebulization', 'Visit purpose', 'purpose', array['opd'], '{}', false, 120),
  ('PURP_CHECKUP', 'General check-up', 'Visit purpose', 'purpose', array['opd'], '{}', false, 130),
  ('PURP_ANC_FU', 'Antenatal / postnatal follow-up', 'Visit purpose', 'purpose', array['opd'], '{}', false, 140),
  ('PURP_PHYSIO', 'Physiotherapy follow-up', 'Visit purpose', 'purpose', array['opd'], '{}', false, 150),
  ('PURP_STOMA', 'Stoma / colostomy care', 'Visit purpose', 'purpose', array['opd'], '{}', false, 160),
  ('PURP_TRACH', 'Tracheostomy care', 'Visit purpose', 'purpose', array['opd'], '{}', false, 170),
  ('PURP_MHPSS', 'Mental health follow-up (MHPSS)', 'Visit purpose', 'purpose', array['opd'], '{}', false, 180),
  ('PURP_VACC', 'Vaccination', 'Visit purpose', 'purpose', array['opd'], '{}', false, 190),
  ('PURP_MUAC', 'MUAC / nutrition screening', 'Visit purpose', 'purpose', array['opd'], '{}', false, 200),
  ('PURP_COD', 'Certificate of death documentation', 'Visit purpose', 'purpose', array['opd'], '{}', false, 210),
  ('TRAU_GSW', 'Gunshot wound', 'Injuries and wounds', 'complaint', array['er', 'opd'], array['GSW', 'bullet', 'shot'], false, 220),
  ('TRAU_SHRAP', 'Explosive / shrapnel injury', 'Injuries and wounds', 'complaint', array['er', 'opd'], array['blast', 'fragment', 'bomb'], false, 230),
  ('TRAU_MINE', 'Landmine / explosive remnant injury', 'Injuries and wounds', 'complaint', array['er', 'opd'], array['mine', 'UXO', 'ERW'], false, 240),
  ('TRAU_STAB', 'Stab wound', 'Injuries and wounds', 'complaint', array['er', 'opd'], '{}', false, 250),
  ('TRAU_CUT', 'Cut / laceration', 'Injuries and wounds', 'complaint', array['er', 'opd'], array['laceration'], false, 260),
  ('TRAU_FB', 'Puncturing foreign body', 'Injuries and wounds', 'complaint', array['er', 'opd'], '{}', false, 270),
  ('TRAU_CRUSH', 'Crush injury', 'Injuries and wounds', 'complaint', array['er', 'opd'], '{}', false, 280),
  ('TRAU_AMP', 'Traumatic amputation', 'Injuries and wounds', 'complaint', array['er', 'opd'], '{}', false, 290),
  ('TRAU_HUMANBITE', 'Human bite', 'Injuries and wounds', 'complaint', array['er', 'opd'], '{}', false, 300),
  ('TRAU_ANIMALBITE', 'Animal bite or sting', 'Injuries and wounds', 'complaint', array['er', 'opd'], '{}', false, 310),
  ('TRAU_OLD', 'Late presentation of old injury', 'Injuries and wounds', 'complaint', array['er', 'opd'], '{}', false, 320),
  ('TRAU_BLUNT', 'Blunt trauma / contusion', 'Injuries and wounds', 'complaint', array['er', 'opd'], '{}', false, 330),
  ('TRAU_FALL', 'Fall', 'Injuries and wounds', 'complaint', array['er', 'opd'], '{}', false, 340),
  ('TRAU_RTA', 'Road traffic accident', 'Injuries and wounds', 'complaint', array['er', 'opd'], array['RTC', 'MVA', 'car accident'], false, 350),
  ('TRAU_SPRAIN', 'Sprain / strain', 'Injuries and wounds', 'complaint', array['er', 'opd'], '{}', false, 360),
  ('TRAU_FRACTURE', 'Fracture', 'Injuries and wounds', 'complaint', array['er', 'opd'], '{}', false, 370),
  ('TRAU_DISLOC', 'Dislocation', 'Injuries and wounds', 'complaint', array['er', 'opd'], '{}', false, 380),
  ('TRAU_SV', 'Sexual violence', 'Injuries and wounds', 'complaint', array['er', 'opd'], array['rape', 'sexual assault'], true, 390),
  ('ENV_BURN', 'Thermal burn', 'Burns and poisoning', 'complaint', array['er', 'opd'], '{}', false, 400),
  ('ENV_CHEM', 'Chemical burn / exposure', 'Burns and poisoning', 'complaint', array['er', 'opd'], '{}', false, 410),
  ('ENV_ELEC', 'Electrical injury / shock', 'Burns and poisoning', 'complaint', array['er', 'opd'], '{}', false, 420),
  ('ENV_HEAT', 'Heat stroke', 'Burns and poisoning', 'complaint', array['er', 'opd'], '{}', false, 430),
  ('ENV_DROWN', 'Near drowning', 'Burns and poisoning', 'complaint', array['er', 'opd'], '{}', false, 440),
  ('ENV_INHAL', 'Smoke / gas / powder inhalation', 'Burns and poisoning', 'complaint', array['er', 'opd'], '{}', false, 450),
  ('ENV_POISON', 'Poisoning', 'Burns and poisoning', 'complaint', array['er', 'opd'], '{}', false, 460),
  ('ENV_OD', 'Drug overdose / intoxication', 'Burns and poisoning', 'complaint', array['er', 'opd'], '{}', false, 470),
  ('ENV_NICOTINE', 'Nicotine exposure', 'Burns and poisoning', 'complaint', array['er', 'opd'], '{}', false, 480),
  ('NEUR_HEADTX', 'Head trauma', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 490),
  ('NEUR_HEADACHE', 'Headache', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 500),
  ('NEUR_DIZZY', 'Dizziness', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 510),
  ('NEUR_VERTIGO', 'Vertigo', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 520),
  ('NEUR_SYNCOPE', 'Syncope', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 530),
  ('NEUR_LOC', 'Altered / loss of consciousness', 'Neurological and mental health', 'complaint', array['er', 'opd'], array['unconscious', 'LOC'], false, 540),
  ('NEUR_SEIZURE', 'Seizure / convulsion (incl. febrile / post-ictal)', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 550),
  ('NEUR_STROKE', 'Suspected stroke (CVA)', 'Neurological and mental health', 'complaint', array['er', 'opd'], array['CVA'], false, 560),
  ('NEUR_WEAK', 'Limb weakness / numbness / paresthesia', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 570),
  ('NEUR_BELL', 'Facial palsy', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 580),
  ('NEUR_MENINGITIS', 'Suspected meningitis', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 590),
  ('NEUR_MHPSS', 'Emotional distress / psychological trauma', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 600),
  ('NEUR_PANIC', 'Anxiety / panic attack', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 610),
  ('NEUR_DEP', 'Depression', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 620),
  ('NEUR_SUICIDE', 'Suicidal attempt / self-harm', 'Neurological and mental health', 'complaint', array['er', 'opd'], array['self-harm', 'overdose'], false, 630),
  ('NEUR_SUBSTANCE', 'Substance misuse', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 640),
  ('NEUR_INSOMNIA', 'Sleep disturbance / insomnia', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 650),
  ('NEUR_CP', 'Static neurological disability (cerebral palsy / post-stroke)', 'Neurological and mental health', 'complaint', array['er', 'opd'], '{}', false, 660),
  ('EYE_TRAUMA', 'Eye trauma', 'Eye', 'complaint', array['er', 'opd'], '{}', false, 670),
  ('EYE_PAIN', 'Eye pain / redness / conjunctivitis', 'Eye', 'complaint', array['er', 'opd'], '{}', false, 680),
  ('EYE_FB', 'Eye foreign body', 'Eye', 'complaint', array['er', 'opd'], '{}', false, 690),
  ('EYE_VISUAL', 'Visual disturbance / blurred vision', 'Eye', 'complaint', array['er', 'opd'], '{}', false, 700),
  ('EYE_ORBITAL', 'Periorbital / orbital swelling or cellulitis', 'Eye', 'complaint', array['er', 'opd'], '{}', false, 710),
  ('ENT_EARPAIN', 'Ear pain / otitis media', 'Ear nose and throat', 'complaint', array['er', 'opd'], '{}', false, 720),
  ('ENT_EARTRAUMA', 'Ear trauma / ear foreign body', 'Ear nose and throat', 'complaint', array['er', 'opd'], '{}', false, 730),
  ('ENT_EPISTAXIS', 'Epistaxis', 'Ear nose and throat', 'complaint', array['er', 'opd'], '{}', false, 740),
  ('ENT_NOSETX', 'Nasal trauma / fracture', 'Ear nose and throat', 'complaint', array['er', 'opd'], '{}', false, 750),
  ('ENT_CONGESTION', 'Nasal congestion / rhinorrhea', 'Ear nose and throat', 'complaint', array['er', 'opd'], '{}', false, 760),
  ('ENT_FB', 'Foreign body nose / ear / throat', 'Ear nose and throat', 'complaint', array['er', 'opd'], '{}', false, 770),
  ('ENT_AIRWAY', 'Hoarseness / upper airway complaint', 'Ear nose and throat', 'complaint', array['er', 'opd'], '{}', false, 780),
  ('ENT_SINUSITIS', 'Sinusitis', 'Ear nose and throat', 'complaint', array['er', 'opd'], '{}', false, 790),
  ('ENT_POLYP', 'Nasal polyps', 'Ear nose and throat', 'complaint', array['er', 'opd'], '{}', false, 800),
  ('DENT_PAIN', 'Dental pain', 'Dental and mouth', 'complaint', array['er', 'opd'], '{}', false, 810),
  ('DENT_ABSCESS', 'Dental abscess / infection', 'Dental and mouth', 'complaint', array['er', 'opd'], '{}', false, 820),
  ('DENT_TRAUMA', 'Dental trauma', 'Dental and mouth', 'complaint', array['er', 'opd'], '{}', false, 830),
  ('DENT_GUM', 'Gum swelling / gingival infection', 'Dental and mouth', 'complaint', array['er', 'opd'], '{}', false, 840),
  ('DENT_THRUSH', 'Oral thrush / mouth sores / stomatitis', 'Dental and mouth', 'complaint', array['er', 'opd'], '{}', false, 850),
  ('RESP_COUGH', 'Cough', 'Respiratory', 'complaint', array['er', 'opd'], '{}', false, 860),
  ('RESP_SOB', 'Shortness of breath', 'Respiratory', 'complaint', array['er', 'opd'], array['dyspnoea', 'dyspnea', 'SOB'], false, 870),
  ('RESP_ASTHMA', 'Asthma exacerbation / wheezing', 'Respiratory', 'complaint', array['er', 'opd'], '{}', false, 880),
  ('RESP_URI', 'Upper respiratory infection / common cold / flu', 'Respiratory', 'complaint', array['er', 'opd'], '{}', false, 890),
  ('RESP_THROAT', 'Sore throat / tonsillitis / pharyngitis', 'Respiratory', 'complaint', array['er', 'opd'], '{}', false, 900),
  ('RESP_PNEUMONIA', 'Pneumonia / chest infection', 'Respiratory', 'complaint', array['er', 'opd'], '{}', false, 910),
  ('RESP_BRONCH', 'Bronchitis / bronchiolitis / croup', 'Respiratory', 'complaint', array['er', 'opd'], '{}', false, 920),
  ('RESP_HEMOPTYSIS', 'Hemoptysis', 'Respiratory', 'complaint', array['er', 'opd'], '{}', false, 930),
  ('RESP_CHOKING', 'Choking / foreign body aspiration', 'Respiratory', 'complaint', array['er', 'opd'], '{}', false, 940),
  ('RESP_PERTUSSIS', 'Whooping cough / pertussis', 'Respiratory', 'complaint', array['er', 'opd'], '{}', false, 950),
  ('RESP_PTX', 'Pneumothorax', 'Respiratory', 'complaint', array['er', 'opd'], '{}', false, 960),
  ('CARD_ARREST', 'Cardiac arrest / collapse', 'Heart and circulation', 'complaint', array['er', 'opd'], array['CPR', 'collapse'], false, 970),
  ('CARD_CP', 'Chest pain / possible ACS', 'Heart and circulation', 'complaint', array['er', 'opd'], array['ACS', 'MI'], false, 980),
  ('CARD_PALP', 'Palpitations / tachycardia', 'Heart and circulation', 'complaint', array['er', 'opd'], '{}', false, 990),
  ('CARD_HF', 'Heart failure / pulmonary edema', 'Heart and circulation', 'complaint', array['er', 'opd'], '{}', false, 1000),
  ('CARD_HTN', 'Hypertensive crisis / uncontrolled hypertension', 'Heart and circulation', 'complaint', array['er', 'opd'], '{}', false, 1010),
  ('CARD_DVT', 'Suspected DVT / vascular limb complaint', 'Heart and circulation', 'complaint', array['er', 'opd'], '{}', false, 1020),
  ('GIS_ABDPAIN', 'Abdominal pain', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1030),
  ('GIS_GASTRITIS', 'Gastritis / epigastric pain / dyspepsia / heartburn', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1040),
  ('GIS_DIARR_W', 'Watery diarrhea', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1050),
  ('GIS_DIARR_B', 'Bloody diarrhea', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1060),
  ('GIS_VOMIT', 'Vomiting (incl. hematemesis)', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1070),
  ('GIS_CONSTIP', 'Constipation', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1080),
  ('GIS_GASTRO', 'Gastroenteritis / food poisoning', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1090),
  ('GIS_GIBLEED', 'GI bleeding (bloody stool / melena)', 'Digestive and abdominal', 'complaint', array['er', 'opd'], array['melaena', 'PR bleed'], false, 1100),
  ('GIS_DISTEND', 'Abdominal distension / possible obstruction', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1110),
  ('GIS_JAUNDICE', 'Jaundice / hepatitis', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1120),
  ('GIS_PERIANAL', 'Perianal complaint (abscess / fissure / fistula / hemorrhoids)', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1130),
  ('GIS_DYSPHAGIA', 'Dysphagia', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1140),
  ('GIS_HERNIA', 'Hernia', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1150),
  ('GIS_BILIARY', 'Biliary disease (gallstone / cholecystitis)', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1160),
  ('GIS_ACUTEABD', 'Acute abdomen / suspected appendicitis', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1170),
  ('GIS_FBSWALLOW', 'Swallowed foreign body', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1180),
  ('GIS_DEHYDRATION', 'Dehydration', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1190),
  ('GIS_STOMA', 'Stoma-related complication (pain / leak / infection)', 'Digestive and abdominal', 'complaint', array['er', 'opd'], '{}', false, 1200),
  ('GU_COLIC', 'Renal colic / flank pain', 'Urinary and genital', 'complaint', array['er', 'opd'], '{}', false, 1210),
  ('GU_UTI', 'UTI / dysuria / burning urination', 'Urinary and genital', 'complaint', array['er', 'opd'], '{}', false, 1220),
  ('GU_RETENTION', 'Urinary retention', 'Urinary and genital', 'complaint', array['er', 'opd'], '{}', false, 1230),
  ('GU_HEMATURIA', 'Hematuria', 'Urinary and genital', 'complaint', array['er', 'opd'], '{}', false, 1240),
  ('GU_SCROTAL', 'Scrotal / testicular pain or swelling', 'Urinary and genital', 'complaint', array['er', 'opd'], '{}', false, 1250),
  ('GU_GENITAL', 'Genital pain / injury', 'Urinary and genital', 'complaint', array['er', 'opd'], '{}', false, 1260),
  ('GU_VOLUME', 'Polyuria / oliguria', 'Urinary and genital', 'complaint', array['er', 'opd'], '{}', false, 1270),
  ('GU_INCONTINENCE', 'Urinary incontinence', 'Urinary and genital', 'complaint', array['er', 'opd'], '{}', false, 1280),
  ('OBS_LABOR', 'Labor / imminent delivery', 'Women''s health (obstetric and gynecological)', 'complaint', array['er', 'opd'], array['labour', 'delivery'], false, 1290),
  ('OBS_BLEED_PREG', 'Vaginal bleeding - pregnancy-related', 'Women''s health (obstetric and gynecological)', 'complaint', array['er', 'opd'], '{}', false, 1300),
  ('OBS_BLEED_NONPREG', 'Vaginal bleeding - non-pregnant', 'Women''s health (obstetric and gynecological)', 'complaint', array['er', 'opd'], '{}', false, 1310),
  ('OBS_AB', 'Abortion / threatened abortion / post-abortion care', 'Women''s health (obstetric and gynecological)', 'complaint', array['er', 'opd'], '{}', false, 1320),
  ('OBS_MENSES', 'Menstrual disorder', 'Women''s health (obstetric and gynecological)', 'complaint', array['er', 'opd'], '{}', false, 1330),
  ('OBS_DISCHARGE', 'Vaginal discharge / infection', 'Women''s health (obstetric and gynecological)', 'complaint', array['er', 'opd'], '{}', false, 1340),
  ('OBS_MASTITIS', 'Mastitis / breast abscess', 'Women''s health (obstetric and gynecological)', 'complaint', array['er', 'opd'], '{}', false, 1350),
  ('OBS_BREASTMASS', 'Breast mass / pain', 'Women''s health (obstetric and gynecological)', 'complaint', array['er', 'opd'], '{}', false, 1360),
  ('OBS_FP', 'Family planning / contraception', 'Women''s health (obstetric and gynecological)', 'complaint', array['er', 'opd'], '{}', false, 1370),
  ('OBS_POSTPARTUM', 'Postnatal complication', 'Women''s health (obstetric and gynecological)', 'complaint', array['er', 'opd'], '{}', false, 1380),
  ('OBS_PRETERM', 'Threatened preterm labor / PROM', 'Women''s health (obstetric and gynecological)', 'complaint', array['er', 'opd'], '{}', false, 1390),
  ('OBS_PREECLAMPSIA', 'Pre-eclampsia / eclampsia', 'Women''s health (obstetric and gynecological)', 'complaint', array['er', 'opd'], '{}', false, 1400),
  ('PAED_NEWBORN', 'Newborn / neonatal problem', 'Newborn and child', 'complaint', array['er', 'opd'], '{}', false, 1410),
  ('PAED_POORFEEDING', 'Poor feeding (paediatric)', 'Newborn and child', 'complaint', array['er', 'opd'], '{}', false, 1420),
  ('DERM_ABSCESS', 'Abscess', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1430),
  ('DERM_CELLULITIS', 'Cellulitis / skin infection', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1440),
  ('DERM_WOUNDINF', 'Wound infection / surgical site infection', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1450),
  ('DERM_RASH', 'Rash / urticaria / mild allergic reaction', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1460),
  ('DERM_SCABIES', 'Scabies / lice', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1470),
  ('DERM_IMPETIGO', 'Impetigo', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1480),
  ('DERM_FUNGAL', 'Fungal skin infection (tinea)', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1490),
  ('DERM_ZOSTER', 'Herpes zoster', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1500),
  ('DERM_VARICELLA', 'Chickenpox', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1510),
  ('DERM_ULCER', 'Skin ulcer / necrosis / gangrene', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1520),
  ('DERM_NAIL', 'Ingrown nail', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1530),
  ('DERM_LUMP', 'Skin lump (lipoma / cyst / ganglion)', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1540),
  ('DERM_PRESSURE', 'Pressure ulcer / bedsore', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1550),
  ('DERM_LYMPH', 'Lymphadenopathy', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1560),
  ('DERM_ITCH', 'Pruritus / itching', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1570),
  ('DERM_DMFOOT', 'Diabetic foot complication', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1580),
  ('DERM_WART', 'Wart / verruca', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1590),
  ('DERM_ACNE', 'Acne', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1600),
  ('DERM_PIGMENT', 'Skin pigmentation / lesion change', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1610),
  ('DERM_HAIR', 'Hair loss', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1620),
  ('DERM_TICK', 'Bedbug / insect infestation on skin', 'Skin and soft tissue', 'complaint', array['er', 'opd'], '{}', false, 1630),
  ('MSK_LBP', 'Low back pain', 'Bones and joints', 'complaint', array['er', 'opd'], '{}', false, 1640),
  ('MSK_JOINT', 'Joint pain / arthritis', 'Bones and joints', 'complaint', array['er', 'opd'], '{}', false, 1650),
  ('MSK_SPASM', 'Muscle spasm / myalgia', 'Bones and joints', 'complaint', array['er', 'opd'], '{}', false, 1660),
  ('MSK_NECK', 'Neck pain / stiffness', 'Bones and joints', 'complaint', array['er', 'opd'], '{}', false, 1670),
  ('MSK_SCIATICA', 'Sciatica', 'Bones and joints', 'complaint', array['er', 'opd'], '{}', false, 1680),
  ('MSK_OSTEOMYELITIS', 'Osteomyelitis', 'Bones and joints', 'complaint', array['er', 'opd'], '{}', false, 1690),
  ('MSK_SEPTICJOINT', 'Septic arthritis', 'Bones and joints', 'complaint', array['er', 'opd'], '{}', false, 1700),
  ('MSK_TENDON', 'Trigger finger / tendon disorder', 'Bones and joints', 'complaint', array['er', 'opd'], '{}', false, 1710),
  ('MSK_STUMP', 'Residual limb / stump complaint (pain / infection / ulcer)', 'Bones and joints', 'complaint', array['er', 'opd'], '{}', false, 1720),
  ('MSK_VARICOSE', 'Varicose veins', 'Bones and joints', 'complaint', array['er', 'opd'], '{}', false, 1730),
  ('SYS_FEVER', 'Fever', 'General and systemic', 'complaint', array['er', 'opd'], '{}', false, 1740),
  ('SYS_SEPSIS', 'Sepsis', 'General and systemic', 'complaint', array['er', 'opd'], '{}', false, 1750),
  ('SYS_ANAPHYLAXIS', 'Anaphylaxis / severe allergic reaction', 'General and systemic', 'complaint', array['er', 'opd'], array['anaphylactic'], false, 1760),
  ('SYS_WEAKNESS', 'General weakness / fatigue / malaise', 'General and systemic', 'complaint', array['er', 'opd'], '{}', false, 1770),
  ('SYS_EDEMA', 'Generalized edema / swelling', 'General and systemic', 'complaint', array['er', 'opd'], '{}', false, 1780),
  ('SYS_MALNUTRITION', 'Malnutrition / MUAC concern', 'General and systemic', 'complaint', array['er', 'opd'], '{}', false, 1790),
  ('SYS_ANEMIA', 'Anemia', 'General and systemic', 'complaint', array['er', 'opd'], '{}', false, 1800),
  ('SYS_HYPERGLY', 'Hyperglycemia / DKA', 'General and systemic', 'complaint', array['er', 'opd'], array['DKA'], false, 1810),
  ('SYS_HYPOGLY', 'Hypoglycemia', 'General and systemic', 'complaint', array['er', 'opd'], '{}', false, 1820),
  ('SYS_NEWDM', 'Newly diagnosed diabetes', 'General and systemic', 'complaint', array['er', 'opd'], '{}', false, 1830),
  ('SYS_VIRAL', 'Mumps / acute viral illness', 'General and systemic', 'complaint', array['er', 'opd'], '{}', false, 1840),
  ('SYS_THAL', 'Thalassemia / chronic hematologic disease', 'General and systemic', 'complaint', array['er', 'opd'], '{}', false, 1850),
  ('SYS_OTHER_MED', 'Other medical complaint', 'General and systemic', 'complaint', array['er', 'opd'], '{}', false, 1860),
  ('SYS_OTHER_SURG', 'Other surgical complaint', 'General and systemic', 'complaint', array['er', 'opd'], '{}', false, 1870)
on conflict (code) do nothing;

-- The seed of what each complaint brings. Minor injuries (cuts, sprains,
-- bites, foreign bodies, an old injury) and isolated eye, ear, nose or
-- dental trauma bring nothing: they do not need an injury score.
insert into public.presenting_complaint_modules (complaint_code, module_key, mode)
select c, m, mode
  from (values
    ('TRAU_GSW', 'trauma', 'attach'),
    ('TRAU_SHRAP', 'trauma', 'attach'),
    ('TRAU_MINE', 'trauma', 'attach'),
    ('TRAU_STAB', 'trauma', 'attach'),
    ('TRAU_CRUSH', 'trauma', 'attach'),
    ('TRAU_AMP', 'trauma', 'attach'),
    ('TRAU_BLUNT', 'trauma', 'attach'),
    ('TRAU_FALL', 'trauma', 'attach'),
    ('TRAU_RTA', 'trauma', 'attach'),
    ('TRAU_FRACTURE', 'trauma', 'attach'),
    ('TRAU_DISLOC', 'trauma', 'attach'),
    ('NEUR_HEADTX', 'trauma', 'attach'),
    ('ENV_BURN', 'burns', 'attach'),
    ('ENV_CHEM', 'burns', 'attach'),
    ('ENV_ELEC', 'burns', 'attach'),
    ('ENV_INHAL', 'burns', 'offer'),
    ('OBS_LABOR', 'maternity', 'attach'),
    ('OBS_BLEED_PREG', 'maternity', 'attach'),
    ('OBS_AB', 'maternity', 'attach'),
    ('OBS_PRETERM', 'maternity', 'attach'),
    ('OBS_PREECLAMPSIA', 'maternity', 'attach'),
    ('OBS_POSTPARTUM', 'maternity', 'attach'),
    ('NEUR_MHPSS', 'mhpss', 'offer'),
    ('NEUR_PANIC', 'mhpss', 'offer'),
    ('NEUR_DEP', 'mhpss', 'offer'),
    ('NEUR_SUICIDE', 'mhpss', 'offer'),
    ('NEUR_SUBSTANCE', 'mhpss', 'offer'),
    ('TRAU_SV', 'mhpss', 'offer')
  ) as seed (c, m, mode)
 where exists (select 1 from public.presenting_complaints where code = c)
   and exists (select 1 from public.clinical_modules where key = m)
on conflict (complaint_code, module_key) do nothing;

-- ---------------------------------------------------------------------------
-- 8. Realtime: an edited list reaches every open dialog
-- ---------------------------------------------------------------------------
do $$
declare
  t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    return;
  end if;
  foreach t in array array['presenting_complaints', 'presenting_complaint_modules',
                           'encounter_complaints'] loop
    if not exists (
      select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. Assertion
-- ---------------------------------------------------------------------------
do $$
begin
  if (select count(*) from public.presenting_complaints) < 187 then
    raise exception 'presenting_complaints seed incomplete';
  end if;
  if exists (select 1 from public.presenting_complaint_modules
              where module_key = 'mhpss' and mode <> 'offer') then
    raise exception 'MHPSS attached by a complaint';
  end if;
end;
$$;
