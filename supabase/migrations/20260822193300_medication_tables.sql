-- Phase 1 schema design: medication ordering + MAR tables.

-- ---------------------------------------------------------------------------
-- medication_orders — source of truth for prescriptions; also backs
-- ActionCategory.medication (MedicationActionOrder is a Dart-side *view* over
-- this table, not a second schema — see field_inventory.md).
-- ---------------------------------------------------------------------------
create table public.medication_orders (
  id uuid primary key default gen_random_uuid(),
  patient_id uuid not null references public.patients (id),
  encounter_id uuid not null references public.encounters (id),
  plan_id uuid not null references public.plans (id),
  diagnosis_id uuid references public.diagnoses (id),
  medication_id text not null,
  medication_name text not null,
  generic_name text,
  dose text not null,
  unit text not null,
  route text not null,
  frequency text not null,
  schedule_type public.medication_schedule_type not null,
  -- 17-field nested object, heterogeneous by `kind` (ScheduleKind, lives
  -- inside this JSONB, not a table column) — interval/clock-times/PRN
  -- caps/infusion params. JSONB is the right call, not 17 nullable columns.
  schedule jsonb not null,
  duration text, -- legacy display string
  course jsonb not null, -- {kind, durationDays?, durationHours?, endDateTime?, maxDoseCount?}
  start_at timestamptz not null,
  stop_at timestamptz,
  indication text,
  priority public.action_priority not null default 'routine',
  instructions text,
  prescribing_clinician text not null,
  prescribing_clinician_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  status public.medication_order_status not null,
  minimum_interval_minutes int, -- PRN
  max_daily_dose text, -- legacy display, not enforced
  max_dose_amount_per_24h numeric,
  max_dose_unit text,
  is_stat boolean not null default false,
  -- Continuous-infusion fields.
  infusion_rate text,
  concentration text,
  carrier_fluid text,
  dosing_unit text,
  titration_target text,
  min_infusion_rate text,
  max_infusion_rate text,
  adjustments text,
  monitoring_requirements text,
  -- Live/mutable infusion state — high write frequency in practice (rate
  -- changes during a running infusion). Kept on the order row for Phase 1 to
  -- match Firestore exactly; if infusion titration turns out to generate
  -- enough concurrent writes to contend with the rest of the order row,
  -- split these three into a separate `infusion_state` table keyed by
  -- medication_order_id. Not worth doing preemptively without write-volume
  -- data from the running app.
  current_infusion_rate text,
  current_infusion_status text,
  paused_at_rate text,
  total_volume_infused_ml numeric,
  parent_order_id uuid references public.medication_orders (id), -- regimen versioning
  version int not null default 1,
  effective_date timestamptz,
  discontinued_at timestamptz,
  discontinued_by text,
  discontinue_reason text
);

create index medication_orders_patient_id_idx on public.medication_orders (patient_id);
create index medication_orders_encounter_id_idx on public.medication_orders (encounter_id);
create index medication_orders_plan_id_idx on public.medication_orders (plan_id);

-- ---------------------------------------------------------------------------
-- medication_administration — immutable MAR events. Amendments append
-- metadata (is_amended/amended_by/amended_at) rather than mutating the
-- original administration fields, matching current Dart semantics.
-- ---------------------------------------------------------------------------
create table public.medication_administration (
  id uuid primary key default gen_random_uuid(),
  medication_order_id uuid not null references public.medication_orders (id),
  dose_occurrence_id uuid, -- FK added after medication_occurrences exists, below
  medication_name text,
  patient_id uuid not null references public.patients (id),
  encounter_id uuid not null references public.encounters (id),
  scheduled_time timestamptz,
  administered_time timestamptz,
  administered_by text,
  witness text,
  dose_given text,
  administered_dose_unit text,
  route_used text,
  status public.administration_status not null,
  reason_not_given text,
  notes text,
  created_at timestamptz not null default now(),
  is_amended boolean not null default false,
  amended_by text,
  amendment_reason text,
  amended_at timestamptz
);

create index medication_administration_order_id_idx on public.medication_administration (medication_order_id);
create index medication_administration_patient_id_idx on public.medication_administration (patient_id);
create index medication_administration_encounter_id_idx on public.medication_administration (encounter_id);

-- ---------------------------------------------------------------------------
-- medication_occurrences — one row per scheduled administration opportunity.
-- Firestore used a deterministic string ID (`${orderId}_${epochMs}`) as a
-- poor-man's uniqueness constraint. Postgres can do this properly: a real
-- UUID PK plus an explicit unique constraint carrying the same intent.
-- ---------------------------------------------------------------------------
create table public.medication_occurrences (
  id uuid primary key default gen_random_uuid(),
  medication_order_id uuid not null references public.medication_orders (id),
  patient_id uuid not null references public.patients (id),
  encounter_id uuid not null references public.encounters (id),
  scheduled_date_time timestamptz not null,
  status public.dose_occurrence_status not null default 'scheduled',
  dose text not null,
  dose_unit text not null,
  route text not null,
  administration_event_id uuid references public.medication_administration (id),
  created_at timestamptz not null default now(),
  metadata jsonb,
  unique (medication_order_id, scheduled_date_time)
);

create index medication_occurrences_encounter_id_idx on public.medication_occurrences (encounter_id);
create index medication_occurrences_order_id_idx on public.medication_occurrences (medication_order_id);

alter table public.medication_administration
  add constraint medication_administration_dose_occurrence_id_fkey
  foreign key (dose_occurrence_id) references public.medication_occurrences (id);

-- ---------------------------------------------------------------------------
-- medication_order_actions — audit log of order lifecycle actions
-- (start/hold/stop/adjust).
-- ---------------------------------------------------------------------------
create table public.medication_order_actions (
  id uuid primary key default gen_random_uuid(),
  medication_order_id uuid not null references public.medication_orders (id),
  medication_name text not null,
  action_type public.medication_order_action_type not null,
  performed_by text not null,
  performed_at timestamptz not null default now(),
  reason text,
  changes jsonb, -- field-level diff, e.g. {"Dose": {"from": "5 mg", "to": "10 mg"}}
  notes text
);

create index medication_order_actions_order_id_idx on public.medication_order_actions (medication_order_id);
