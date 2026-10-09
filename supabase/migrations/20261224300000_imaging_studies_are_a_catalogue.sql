-- Migration: 20261224300000_imaging_studies_are_a_catalogue.sql
-- Description: The imaging studies a clinician may ask for are a catalogue.
--
-- The studies were written into five ordering screens - the plan form, the
-- ER stat orders, the MCI presets, the OPD quick orders and verbal orders -
-- each with its own list, and the radiology form guessed a study's modality
-- from its name. Nothing said who performs a study, whether it can be done
-- at the bedside, or whether it is done here at all.
--
--   - imaging_studies holds one row per orderable study. Its code is kept on
--     every order of it, so an order still reads after the study is renamed.
--   - performed_by: 'radiographer' studies reach the radiology worklist;
--     'clinician' studies - ultrasound - are a doctor's, never a
--     technician's.
--   - point_of_care: the treating doctor performs and records the study
--     (eFAST) instead of requesting it. Only a doctor's study can be.
--   - availability: 'referral' studies (CT, MRI) are not done here; the
--     patient is referred to referral_facility, free text, for them. A
--     referral is neither portable nor done at the bedside.
--   - portable_capable: the study can be done at the bedside. Only a
--     portable study is booked for a time.
--   - manage_imaging_catalog is new and gates every write; reads stay open
--     to any active user, as the laboratory catalog's do (20261018100000).
--     admin and xrayTech hold it.
--
-- Re-runnable: the table and policies are created if missing, the seed
-- inserts only codes not already there.

-- ---------------------------------------------------------------------------
-- 1. Table
-- ---------------------------------------------------------------------------
create table if not exists public.imaging_studies (
  id                  uuid primary key default gen_random_uuid(),
  code                text not null,
  name                text not null,
  modality            text not null,
  body_region         text,
  performed_by        text not null default 'radiographer',
  availability        text not null default 'in_house',
  portable_capable    boolean not null default false,
  point_of_care       boolean not null default false,
  requires_laterality boolean not null default false,
  contrast_available  boolean not null default false,
  referral_facility   text,
  instructions        text,
  findings_form       text,
  is_active           boolean not null default true,
  sort_order          int not null default 0,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),

  constraint imaging_studies_code_unique unique (code),
  constraint imaging_studies_code_check check (code ~ '^[a-z0-9_]+$'),
  constraint imaging_studies_name_check check (length(trim(name)) > 0),
  constraint imaging_studies_modality_check
    check (modality in ('xray', 'ultrasound', 'ct', 'mri', 'fluoroscopy', 'echo')),
  constraint imaging_studies_performed_by_check
    check (performed_by in ('radiographer', 'clinician')),
  constraint imaging_studies_availability_check
    check (availability in ('in_house', 'referral')),
  constraint imaging_studies_findings_form_check
    check (findings_form is null or findings_form in ('efast')),
  constraint imaging_studies_point_of_care_is_a_doctors
    check (not point_of_care or performed_by = 'clinician'),
  constraint imaging_studies_referral_is_not_bedside
    check (availability = 'in_house' or (not portable_capable and not point_of_care))
);

create index if not exists imaging_studies_active_idx
  on public.imaging_studies (sort_order) where is_active;

drop trigger if exists imaging_studies_touch_updated_at on public.imaging_studies;
create trigger imaging_studies_touch_updated_at
  before update on public.imaging_studies
  for each row execute function public.touch_updated_at();

comment on table public.imaging_studies is
  'The orderable imaging studies: who performs each, whether it can be done '
  'at the bedside, and whether the patient is referred out for it.';

-- ---------------------------------------------------------------------------
-- 2. Permission
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['manage_imaging_catalog']) as code
),
updated_at = now()
where id in ('admin', 'xrayTech');

-- ---------------------------------------------------------------------------
-- 3. Row level security
-- ---------------------------------------------------------------------------
alter table public.imaging_studies enable row level security;

drop policy if exists imaging_studies_read on public.imaging_studies;
create policy imaging_studies_read on public.imaging_studies
  for select using (public.is_active_user());

drop policy if exists imaging_studies_admin on public.imaging_studies;
create policy imaging_studies_admin on public.imaging_studies
  for all using (public.has_permission('manage_imaging_catalog'))
  with check (public.has_permission('manage_imaging_catalog'));

comment on policy imaging_studies_admin on public.imaging_studies is
  'Writing the imaging catalogue needs manage_imaging_catalog.';

-- ---------------------------------------------------------------------------
-- 4. Realtime
-- ---------------------------------------------------------------------------
do $$ begin
  alter publication supabase_realtime add table public.imaging_studies;
exception when others then null;
end $$;

-- ---------------------------------------------------------------------------
-- 5. Seed: the studies a site starts with (BuiltInImagingCatalog.standard)
-- ---------------------------------------------------------------------------
insert into public.imaging_studies
  (code, name, modality, body_region, performed_by, availability,
   portable_capable, point_of_care, requires_laterality, contrast_available,
   findings_form, instructions, sort_order)
values
  -- X-ray: the radiographer's, in the department or at the bedside.
  ('xr_chest',          'Chest X-ray',               'xray', 'Chest',               'radiographer', 'in_house', true,  false, false, false, null, null, 10),
  ('xr_abdomen',        'Abdomen X-ray',             'xray', 'Abdomen',             'radiographer', 'in_house', true,  false, false, false, null, null, 20),
  ('xr_pelvis',         'Pelvis X-ray (AP)',         'xray', 'Pelvis',              'radiographer', 'in_house', true,  false, false, false, null, null, 30),
  ('xr_skull',          'Skull X-ray',               'xray', 'Head',                'radiographer', 'in_house', false, false, false, false, null, null, 40),
  ('xr_cspine',         'Cervical spine X-ray',      'xray', 'Cervical spine',      'radiographer', 'in_house', true,  false, false, false, null, null, 50),
  ('xr_tlspine',        'Thoracolumbar spine X-ray', 'xray', 'Thoracolumbar spine', 'radiographer', 'in_house', false, false, false, false, null, null, 60),
  ('xr_shoulder',       'Shoulder X-ray',            'xray', 'Shoulder',            'radiographer', 'in_house', false, false, true,  false, null, null, 70),
  ('xr_humerus',        'Humerus X-ray',             'xray', 'Upper arm',           'radiographer', 'in_house', true,  false, true,  false, null, null, 80),
  ('xr_elbow',          'Elbow X-ray',               'xray', 'Elbow',               'radiographer', 'in_house', false, false, true,  false, null, null, 90),
  ('xr_forearm',        'Forearm X-ray',             'xray', 'Forearm',             'radiographer', 'in_house', true,  false, true,  false, null, null, 100),
  ('xr_wrist_hand',     'Wrist & hand X-ray',        'xray', 'Wrist and hand',      'radiographer', 'in_house', false, false, true,  false, null, null, 110),
  ('xr_hip',            'Hip X-ray',                 'xray', 'Hip',                 'radiographer', 'in_house', false, false, true,  false, null, null, 120),
  ('xr_femur',          'Femur X-ray',               'xray', 'Thigh',               'radiographer', 'in_house', true,  false, true,  false, null, null, 130),
  ('xr_knee',           'Knee X-ray',                'xray', 'Knee',                'radiographer', 'in_house', true,  false, true,  false, null, null, 140),
  ('xr_tibfib',         'Tibia & fibula X-ray',      'xray', 'Lower leg',           'radiographer', 'in_house', true,  false, true,  false, null, null, 150),
  ('xr_ankle_foot',     'Ankle & foot X-ray',        'xray', 'Ankle and foot',      'radiographer', 'in_house', false, false, true,  false, null, null, 160),
  -- Ultrasound: a doctor's, never on the radiographer's worklist.
  ('us_efast',          'eFAST',                     'ultrasound', 'Chest and abdomen', 'clinician', 'in_house', true, true,  false, false, 'efast',
     'Extended focused assessment with sonography for trauma, recorded by the examining doctor.', 200),
  ('us_abdomen',        'Abdominal ultrasound',      'ultrasound', 'Abdomen',       'clinician', 'in_house', true,  false, false, false, null, null, 210),
  ('us_pelvis',         'Pelvic ultrasound',         'ultrasound', 'Pelvis',        'clinician', 'in_house', true,  false, false, false, null, null, 220),
  ('us_obstetric',      'Obstetric ultrasound',      'ultrasound', 'Pelvis',        'clinician', 'in_house', true,  false, false, false, null, null, 230),
  ('us_soft_tissue',    'Soft tissue ultrasound',    'ultrasound', 'Soft tissue',   'clinician', 'in_house', true,  false, false, false, null,
     'Collection, abscess or foreign body: name the site.', 240),
  ('us_dvt',            'Leg venous Doppler (DVT)',  'ultrasound', 'Lower limb',    'clinician', 'in_house', true,  false, true,  false, null, null, 250),
  ('echo_focused',      'Focused echocardiography',  'echo',       'Heart',         'clinician', 'in_house', true,  false, false, false, null, null, 260),
  -- CT and MRI: not done here; the patient is referred.
  ('ct_head',           'CT head',                   'ct',  'Head',               'radiographer', 'referral', false, false, false, false, null, null, 300),
  ('ct_cspine',         'CT cervical spine',         'ct',  'Cervical spine',     'radiographer', 'referral', false, false, false, false, null, null, 310),
  ('ct_chest',          'CT chest',                  'ct',  'Chest',              'radiographer', 'referral', false, false, false, true,  null, null, 320),
  ('ct_abdomen_pelvis', 'CT abdomen & pelvis',       'ct',  'Abdomen and pelvis', 'radiographer', 'referral', false, false, false, true,  null, null, 330),
  ('ct_angiography',    'CT angiography',            'ct',  'Vessels',            'radiographer', 'referral', false, false, false, true,  null,
     'Name the vessel or limb.', 340),
  ('mri_brain',         'MRI brain',                 'mri', 'Head',               'radiographer', 'referral', false, false, false, true,  null, null, 400),
  ('mri_spine',         'MRI spine',                 'mri', 'Spine',              'radiographer', 'referral', false, false, false, true,  null,
     'Name the level.', 410)
on conflict (code) do nothing;

-- ---------------------------------------------------------------------------
-- 6. Assertion: fail rather than deploy a catalogue nobody can edit.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from public.roles
     where id = 'admin' and permissions @> array['manage_imaging_catalog']
  ) then
    raise exception 'admin does not hold manage_imaging_catalog; the imaging catalogue would be read-only for everyone.';
  end if;
end $$;
