-- Phase 1 schema design: core reference + identity tables.
--
-- ID STRATEGY DECISION: every table uses `uuid default gen_random_uuid()`
-- as its primary key, not the original Firestore auto-ID (a 20-char base62
-- string). Firestore IDs are not valid UUIDs, so this means Phase 2's
-- one-time data migration script must build an old-Firestore-ID -> new-UUID
-- mapping table and rewrite every foreign-key reference during import. That
-- one-time cost buys a schema that never mixes ID formats and lets new rows
-- use Postgres's native `gen_random_uuid()` instead of an app-side ID
-- generator. Flagging this here since it's the one decision in this file
-- with real Phase 2 consequences — revisit before Phase 2 starts if a
-- straight text-PK passthrough is preferred instead.
--
-- profiles.id is the one exception: it must equal auth.users.id (Supabase
-- Auth already assigns a uuid there), so it has no default of its own.

-- ---------------------------------------------------------------------------
-- profiles (was: `users` collection, referenced from auth_service.dart)
-- ---------------------------------------------------------------------------
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null,
  email text not null,
  role public.user_role not null default 'nurse',
  theme_mode text,
  photo_url text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

comment on table public.profiles is
  'Staff profile, keyed 1:1 with auth.users. role drives RLS everywhere else.';

-- ---------------------------------------------------------------------------
-- patients
-- ---------------------------------------------------------------------------
create table public.patients (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  date_of_birth date not null,
  national_id text not null,
  gender public.gender not null,
  phone_numbers text[] not null default '{}',
  blood_group text,
  allergies text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Not unique yet: Firestore had no uniqueness constraint on national_id, and
-- Phase 2's import may surface pre-existing duplicates. Add a unique index
-- later once the migrated data is confirmed clean.
create index patients_national_id_idx on public.patients (national_id);
create index patients_updated_at_idx on public.patients (updated_at desc);

-- ---------------------------------------------------------------------------
-- wards
-- ---------------------------------------------------------------------------
create table public.wards (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  code text not null,
  capacity int not null,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- operation_theaters
-- ---------------------------------------------------------------------------
create table public.operation_theaters (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  code text not null,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- outpatient_clinics
-- ---------------------------------------------------------------------------
create table public.outpatient_clinics (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  code text not null,
  available_days int[] not null default '{}', -- 1-7
  start_time text not null, -- "HH:mm", kept as text to match app's own parsing
  end_time text not null,
  attending_doctor text,
  location text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- encounters (was: `encounters` collection; ClinicalService model)
-- ---------------------------------------------------------------------------
create table public.encounters (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients (id),
  type public.service_type not null,
  "timestamp" timestamptz not null,
  created_by text,
  admission_date_time timestamptz,
  discharge_date_time timestamptz,
  ward_number text,
  bed_number text,
  parent_encounter_id uuid references public.encounters (id),
  is_admission_scheduled boolean not null default false,
  icrc_id text,
  referred_hospital_name text,
  discharge_type public.discharge_type,
  follow_up_encounter_id uuid references public.encounters (id),
  is_daycare boolean not null default false,
  is_no_show boolean not null default false,
  clinic_id uuid references public.outpatient_clinics (id),
  clinic_name text, -- denormalized copy, matches Firestore; not FK-derived on read
  triage_level public.er_triage_level,
  referral_source text,
  arrival_mode text,
  arrival_mobility text,
  accompanied_by text
);

create index encounters_patient_id_idx on public.encounters (patient_id);
create index encounters_clinic_id_idx on public.encounters (clinic_id);
create index encounters_timestamp_idx on public.encounters ("timestamp" desc);
