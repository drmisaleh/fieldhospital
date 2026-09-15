-- Migration: 20260915800000_maternity_delivery.sql
-- Description: Maternity clinical records, part 2 — the delivery and the
-- newborns, and registering a live-born baby as a patient of its own.
--
--   - patients.mother_patient_id: a registered newborn's mother.
--   - deliveries: one per pregnancy — mode, placenta, blood loss, perineum,
--     uterotonic, complications, the mother's condition. Recording one
--     closes the pregnancy (delivered) and its open labour.
--   - newborns: one row per baby (birth_order 1, 2… for multiples) — sex,
--     outcome, weight, Apgar at 1 and 5 minutes, resuscitation and early
--     care. mother_patient_id is copied from the delivery for streams;
--     patient_id is set only by register_newborn.
--   - register_newborn(): creates the baby's patient record, linked to the
--     mother, and links the newborn row to it, in one transaction. Only a
--     live-born baby is registered; a second call returns the same patient.
--   - Writes follow the pregnancy/labour permissions; registering a patient
--     needs create_encounter, as registering any patient does.

-- ---------------------------------------------------------------------------
-- 1. A newborn's mother
-- ---------------------------------------------------------------------------
alter table public.patients
  add column if not exists mother_patient_id uuid references public.patients (id);

create index if not exists patients_mother_idx on public.patients (mother_patient_id);

-- ---------------------------------------------------------------------------
-- 2. deliveries
-- ---------------------------------------------------------------------------
create table if not exists public.deliveries (
  id                    uuid primary key default gen_random_uuid(),
  pregnancy_id          uuid not null unique references public.pregnancies (id) on delete cascade,
  labour_id             uuid references public.labour_records (id),
  encounter_id          uuid not null references public.encounters (id),
  patient_id            uuid not null references public.patients (id),
  delivered_at          timestamptz not null,
  mode                  text not null check (mode in
                          ('spontaneous_vaginal', 'vacuum', 'forceps', 'breech_vaginal', 'caesarean')),
  caesarean_indication  text,
  placenta              text check (placenta in ('complete', 'incomplete', 'manual_removal', 'retained')),
  placenta_at           timestamptz,
  blood_loss_ml         int check (blood_loss_ml between 0 and 10000),
  perineum              text check (perineum in
                          ('intact', 'first_degree', 'second_degree', 'third_degree', 'fourth_degree', 'episiotomy')),
  perineum_repaired     boolean,
  uterotonic            text,
  complications         text[] not null default '{}',
  mother_condition      text check (mother_condition in ('stable', 'critical', 'referred', 'died')),
  attendant_name        text,
  notes                 text,
  created_by            uuid default auth.uid(),
  created_at            timestamptz not null default now(),
  updated_at            timestamptz
);

create index if not exists deliveries_patient_idx on public.deliveries (patient_id);

create or replace function public.deliveries_guard()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_patient uuid;
  v_status  text;
begin
  select patient_id, status into v_patient, v_status
    from public.pregnancies where id = new.pregnancy_id;
  -- The mother is always the pregnancy's; whatever the client sent is ignored.
  new.patient_id := v_patient;
  if tg_op = 'INSERT' then
    if v_status is distinct from 'active' then
      raise exception 'A delivery can only be recorded for an active pregnancy.'
        using errcode = 'P0001';
    end if;
  else
    new.updated_at := now();
  end if;
  return new;
end;
$$;

drop trigger if exists deliveries_guard on public.deliveries;
create trigger deliveries_guard
  before insert or update on public.deliveries
  for each row execute function public.deliveries_guard();

-- A delivery ends the pregnancy and its labour.
create or replace function public.deliveries_close_pregnancy()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  update public.labour_records
     set status = 'delivered'
   where pregnancy_id = new.pregnancy_id and status = 'active';
  update public.pregnancies
     set status = 'delivered'
   where id = new.pregnancy_id and status = 'active';
  return new;
end;
$$;

drop trigger if exists deliveries_close_pregnancy on public.deliveries;
create trigger deliveries_close_pregnancy
  after insert on public.deliveries
  for each row execute function public.deliveries_close_pregnancy();

-- ---------------------------------------------------------------------------
-- 3. newborns
-- ---------------------------------------------------------------------------
create table if not exists public.newborns (
  id                     uuid primary key default gen_random_uuid(),
  delivery_id            uuid not null references public.deliveries (id) on delete cascade,
  mother_patient_id      uuid not null references public.patients (id),
  birth_order            int not null default 1 check (birth_order between 1 and 8),
  born_at                timestamptz not null,
  sex                    text not null check (sex in ('male', 'female', 'indeterminate')),
  outcome                text not null check (outcome in
                           ('live', 'fresh_stillbirth', 'macerated_stillbirth', 'early_neonatal_death')),
  weight_g               int check (weight_g between 200 and 7000),
  apgar_minute_one       int check (apgar_minute_one between 0 and 10),
  apgar_minute_five      int check (apgar_minute_five between 0 and 10),
  resuscitation          text check (resuscitation in ('none', 'stimulation', 'bag_mask', 'advanced')),
  breastfed_within_hour  boolean,
  vitamin_k              boolean,
  eye_prophylaxis        boolean,
  anomalies              text,
  notes                  text,
  patient_id             uuid unique references public.patients (id),
  created_at             timestamptz not null default now(),
  updated_at             timestamptz,

  unique (delivery_id, birth_order)
);

create index if not exists newborns_mother_idx on public.newborns (mother_patient_id);

create or replace function public.newborns_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.mother_patient_id := (select patient_id from public.deliveries where id = new.delivery_id);
  if tg_op = 'UPDATE' then
    new.updated_at := now();
    -- Only register_newborn links a baby to its patient record.
    if new.patient_id is distinct from old.patient_id
       and current_setting('app.registering_newborn', true) is distinct from 'on' then
      new.patient_id := old.patient_id;
    end if;
  elsif new.patient_id is not null then
    new.patient_id := null;
  end if;
  return new;
end;
$$;

drop trigger if exists newborns_guard on public.newborns;
create trigger newborns_guard
  before insert or update on public.newborns
  for each row execute function public.newborns_guard();

-- ---------------------------------------------------------------------------
-- 4. register_newborn
-- ---------------------------------------------------------------------------
create or replace function public.register_newborn(
  p_newborn_id    uuid,
  p_name          text,
  p_national_id   text default null,
  p_date_of_birth date default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_baby    public.newborns;
  v_patient uuid;
begin
  if not public.has_permission('create_encounter') then
    raise exception 'You do not have permission to register patients.' using errcode = '42501';
  end if;
  select * into v_baby from public.newborns where id = p_newborn_id for update;
  if not found then
    raise exception 'Newborn % was not found.', p_newborn_id using errcode = 'P0002';
  end if;
  if v_baby.patient_id is not null then
    return v_baby.patient_id;
  end if;
  if v_baby.outcome not in ('live', 'early_neonatal_death') then
    raise exception 'A stillborn baby is not registered as a patient.' using errcode = 'P0001';
  end if;
  if nullif(trim(coalesce(p_name, '')), '') is null then
    raise exception 'Give the baby a name to register.' using errcode = '22023';
  end if;

  insert into public.patients (name, date_of_birth, national_id, gender, mother_patient_id)
  values (
    trim(p_name),
    coalesce(p_date_of_birth, v_baby.born_at::date),
    coalesce(nullif(trim(coalesce(p_national_id, '')), ''), ''),
    case v_baby.sex when 'male' then 'male' when 'female' then 'female' else 'other' end::public.gender,
    v_baby.mother_patient_id
  )
  returning id into v_patient;

  perform set_config('app.registering_newborn', 'on', true);
  update public.newborns set patient_id = v_patient where id = p_newborn_id;
  perform set_config('app.registering_newborn', 'off', true);
  return v_patient;
end;
$$;

grant execute on function public.register_newborn(uuid, text, text, date) to authenticated;

-- ---------------------------------------------------------------------------
-- 5. RLS
-- ---------------------------------------------------------------------------
alter table public.deliveries enable row level security;
alter table public.newborns enable row level security;

do $$
declare
  t text;
begin
  foreach t in array array['deliveries', 'newborns'] loop
    execute format('drop policy if exists %I_select on public.%I', t, t);
    execute format('create policy %I_select on public.%I for select using (public.is_active_user())', t, t);
    execute format('drop policy if exists %I_insert on public.%I', t, t);
    execute format(
      'create policy %I_insert on public.%I for insert with check (
         public.has_permission(''record_vitals'') or public.has_permission(''enter_progress_note''))', t, t);
    execute format('drop policy if exists %I_update on public.%I', t, t);
    execute format(
      'create policy %I_update on public.%I for update using (
         public.has_permission(''record_vitals'') or public.has_permission(''enter_progress_note''))', t, t);
    execute format('drop policy if exists %I_delete on public.%I', t, t);
    execute format(
      'create policy %I_delete on public.%I for delete using (public.has_permission(''delete_records''))', t, t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 6. Realtime
-- ---------------------------------------------------------------------------
do $$
begin
  alter publication supabase_realtime add table public.deliveries, public.newborns;
exception when duplicate_object then
  null;
end $$;
