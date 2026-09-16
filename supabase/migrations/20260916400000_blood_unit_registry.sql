-- Migration: 20260916400000_blood_unit_registry.sql
-- Description: The blood bank's unit registry (docs/blood-bank-design.md,
-- phase 1). A bag of blood becomes a real object with one identity and one
-- lifecycle.
--
-- Blood exists in this database today only as a formulary type: a
-- fluid_products row whose component is prbc, wholeBlood, ffp, platelets or
-- cryoprecipitate (20260911180000). That is a catalogue line, not stock. So
-- transfusion_observations.unit_number is free text with no referent
-- (20260911210000:30), and the two-nurse bedside check verifies a typed
-- string: nothing can tell that a bag exists, is unexpired, passed screening,
-- or belongs to this patient.
--
--   - blood_units: the aggregate. One row per physical bag, keyed by its
--     donation number. Component, ABO and RhD are columns because every
--     listing filters on them; screening results are jsonb because the assay
--     panel varies by deployment.
--   - blood_unit_events: append-only. Every status change with who made it
--     and why. blood_units.status is the cached head, so the ledger - not the
--     column - is the traceability record, and a trigger refuses any update
--     or delete, including by an admin.
--   - Shelf life is per component, and fresh whole blood from a walking panel
--     is 24 hours rather than the 35 days of a CPDA-1 collection, so is_fresh
--     is a column rather than a second component. A thawed plasma or cryo
--     unit expires on its thaw, not its frozen date: blood_unit_use_by is the
--     one place that decides, and the sweep and every check read it.
--   - A unit leaves quarantine only when every mandatory assay is recorded
--     non-reactive (blood_screening_complete). Receiving is not screening:
--     receive_blood_unit always lands a unit in quarantine, whatever it is
--     told.
--   - expire_blood_units discards what is past its use-by, hourly under
--     pg_cron where that is available and otherwise whenever the blood bank
--     is opened. Expiry is a discard with a reason, not a status of its own.
--
-- This phase writes only quarantine, available and discarded. reserved,
-- crossmatched, issued, transfused and returned are in the vocabulary from
-- the start so phase 3 need not alter it, and issue_blood arrives with the
-- function that uses it.

-- ---------------------------------------------------------------------------
-- 1. Permissions. array_agg(distinct ...) keeps this idempotent.
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['access_blood_bank']) as code
),
updated_at = now()
where id in ('admin', 'doctor', 'surgeon', 'anesthetist', 'nurse', 'labTech');

update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['manage_blood_bank']) as code
),
updated_at = now()
where id in ('admin', 'labTech');

-- labTech is not a system role, so a facility may have deleted or renamed it.
-- Say so rather than fail: the permission can be granted from the roles
-- screen to whichever role runs the blood bank.
do $$
begin
  if not exists (
    select 1 from public.roles
     where 'manage_blood_bank' = any (permissions)
       and id <> 'admin'
  ) then
    raise notice 'No role other than admin holds manage_blood_bank; grant it to the blood bank''s role.';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Fridges and coolers are stock locations
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_constraint where conname = 'stock_locations_kind_check') then
    alter table public.stock_locations drop constraint stock_locations_kind_check;
  end if;
  alter table public.stock_locations
    add constraint stock_locations_kind_check
    check (kind in ('pharmacy', 'ward', 'er', 'ot', 'opd', 'bloodbank'));
end $$;

insert into public.stock_locations (code, name, kind)
values ('bloodbank', 'Blood Bank', 'bloodbank')
on conflict (code) do update set name = excluded.name;

-- ---------------------------------------------------------------------------
-- 3. Shelf life
-- ---------------------------------------------------------------------------

-- The expiry a unit gets when the blood bank does not state one. Fresh whole
-- blood from a walking panel is 24 hours; a CPDA-1 whole blood collection is
-- 35 days and an additive-solution red cell 42.
create or replace function public.blood_default_expiry(
  p_component    text,
  p_is_fresh     boolean,
  p_collected_at timestamptz
)
returns timestamptz
language sql
immutable
as $$
  select p_collected_at + case
    when p_is_fresh                 then interval '24 hours'
    when p_component = 'wholeBlood' then interval '35 days'
    when p_component = 'prbc'       then interval '42 days'
    when p_component = 'platelets'  then interval '5 days'
    else interval '36 months'  -- ffp and cryoprecipitate, frozen
  end;
$$;

comment on function public.blood_default_expiry(text, boolean, timestamptz) is
  'The expiry a unit of this component gets when none is stated. Fresh whole blood is 24 hours.';

-- When a unit must be used by: the earlier of its own expiry and the limit
-- its thaw imposes. Plasma is good for 24 hours after thawing and
-- cryoprecipitate for 4, however long the frozen date had left.
create or replace function public.blood_unit_use_by(
  p_component  text,
  p_expires_at timestamptz,
  p_thawed_at  timestamptz
)
returns timestamptz
language sql
immutable
as $$
  select case
    when p_thawed_at is null then p_expires_at
    when p_component = 'ffp'
      then least(p_expires_at, p_thawed_at + interval '24 hours')
    when p_component = 'cryoprecipitate'
      then least(p_expires_at, p_thawed_at + interval '4 hours')
    else p_expires_at
  end;
$$;

comment on function public.blood_unit_use_by(text, timestamptz, timestamptz) is
  'When a unit must be used by: the earlier of its expiry and its post-thaw limit.';

-- Whether every mandatory assay is recorded non-reactive. The panel is the
-- one the ICRC requires; a deployment adding an assay adds it here.
create or replace function public.blood_screening_complete(p_screening jsonb)
returns boolean
language sql
immutable
as $$
  select p_screening is not null
     and not exists (
       select 1
         from unnest(array['hiv', 'hbsag', 'hcv', 'syphilis', 'malaria']) as assay
        where coalesce(p_screening -> assay ->> 'result', '') <> 'nonReactive'
     );
$$;

comment on function public.blood_screening_complete(jsonb) is
  'True when HIV, HBsAg, HCV, syphilis and malaria are all recorded non-reactive.';

-- ---------------------------------------------------------------------------
-- 4. blood_units
-- ---------------------------------------------------------------------------
create table if not exists public.blood_units (
  id                     uuid primary key default gen_random_uuid(),
  donation_number        text not null,
  component              text not null,
  abo                    text not null,
  rh                     text not null,
  is_fresh               boolean not null default false,
  volume_ml              numeric not null,
  collected_at           timestamptz not null,
  expires_at             timestamptz not null,
  thawed_at              timestamptz,
  status                 text not null default 'quarantine',
  location_code          text not null default 'bloodbank'
                           references public.stock_locations (code),
  screening              jsonb not null default '{}'::jsonb,
  -- Null where a supplier withholds donor identity; supplier_ref then carries
  -- the traceability handle instead. blood_donors arrives with phase 6.
  donor_id               uuid,
  supplier_ref           text,
  -- Set from phase 3, when a unit is held for a named patient.
  reserved_for_patient_id uuid references public.patients (id),
  issued_at              timestamptz,
  discarded_at           timestamptz,
  discard_reason         text,
  created_at             timestamptz not null default now(),
  updated_at             timestamptz not null default now(),
  -- Same five values in the same order as fluid_products' own check
  -- (20260911180000): one vocabulary for prescribing and for stock.
  constraint blood_units_component_check
    check (component in ('prbc', 'wholeBlood', 'ffp', 'platelets', 'cryoprecipitate')),
  constraint blood_units_abo_check check (abo in ('o', 'a', 'b', 'ab')),
  constraint blood_units_rh_check check (rh in ('positive', 'negative')),
  constraint blood_units_status_check
    check (status in ('quarantine', 'available', 'reserved', 'crossmatched',
                      'issued', 'transfused', 'returned', 'discarded')),
  constraint blood_units_volume_check check (volume_ml > 0),
  constraint blood_units_expiry_check check (expires_at > collected_at),
  constraint blood_units_thaw_check
    check (thawed_at is null or thawed_at >= collected_at),
  -- Only a frozen component is thawed.
  constraint blood_units_thaw_component_check
    check (thawed_at is null or component in ('ffp', 'cryoprecipitate')),
  -- A held unit names the patient it is held for; a free one does not.
  constraint blood_units_reserved_check
    check ((status in ('reserved', 'crossmatched', 'issued', 'transfused'))
           = (reserved_for_patient_id is not null)),
  constraint blood_units_issued_check
    check ((status = 'issued') <= (issued_at is not null)),
  constraint blood_units_discarded_check
    check ((status = 'discarded')
           = (discarded_at is not null and nullif(trim(coalesce(discard_reason, '')), '') is not null)),
  -- Only fresh whole blood is fresh.
  constraint blood_units_fresh_check
    check (not is_fresh or component = 'wholeBlood')
);

create unique index if not exists blood_units_donation_number_uidx
  on public.blood_units (lower(trim(donation_number)));
create index if not exists blood_units_status_idx on public.blood_units (status);
create index if not exists blood_units_group_idx
  on public.blood_units (component, abo, rh) where status = 'available';
create index if not exists blood_units_expiry_idx on public.blood_units (expires_at);
create index if not exists blood_units_reserved_idx
  on public.blood_units (reserved_for_patient_id) where reserved_for_patient_id is not null;

comment on table public.blood_units is
  'One physical bag of blood, keyed by its donation number. status is the cached head of blood_unit_events.';

-- ---------------------------------------------------------------------------
-- 5. The ledger
-- ---------------------------------------------------------------------------
create table if not exists public.blood_unit_events (
  id              uuid primary key default gen_random_uuid(),
  blood_unit_id   uuid not null references public.blood_units (id),
  from_status     text,
  to_status       text not null,
  patient_id      uuid references public.patients (id),
  performed_by    text not null,
  performed_by_id uuid,
  performed_at    timestamptz not null default now(),
  reason          text,
  details         jsonb not null default '{}'::jsonb
);

create index if not exists blood_unit_events_unit_idx
  on public.blood_unit_events (blood_unit_id, performed_at);
create index if not exists blood_unit_events_patient_idx
  on public.blood_unit_events (patient_id, performed_at)
  where patient_id is not null;

comment on table public.blood_unit_events is
  'Every status change of a unit, signed. Append-only: never updated or deleted, so lookback is a query.';

-- Append-only, including for an admin. Traceability is the point of this
-- table; a corrected event is a new event.
create or replace function public.blood_unit_events_append_only()
returns trigger
language plpgsql
as $$
begin
  raise exception 'blood_unit_events is append-only; record a correcting event instead.'
    using errcode = '42501';
end;
$$;

drop trigger if exists blood_unit_events_no_update on public.blood_unit_events;
create trigger blood_unit_events_no_update
  before update or delete on public.blood_unit_events
  for each row execute function public.blood_unit_events_append_only();

-- ---------------------------------------------------------------------------
-- 6. Read with access_blood_bank; written only by the functions below
-- ---------------------------------------------------------------------------
alter table public.blood_units enable row level security;
alter table public.blood_unit_events enable row level security;

drop policy if exists blood_units_select on public.blood_units;
create policy blood_units_select on public.blood_units
  for select using (public.has_permission('access_blood_bank'));

drop policy if exists blood_unit_events_select on public.blood_unit_events;
create policy blood_unit_events_select on public.blood_unit_events
  for select using (public.has_permission('access_blood_bank'));

-- ---------------------------------------------------------------------------
-- 7. Receiving, screening, discarding
-- ---------------------------------------------------------------------------

-- One event plus the unit's cached head, in one place.
create or replace function public.record_blood_unit_event(
  p_unit        public.blood_units,
  p_to_status   text,
  p_reason      text default null,
  p_patient_id  uuid default null,
  p_details     jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text;
begin
  select name into v_name from public.profiles where id = auth.uid();
  insert into public.blood_unit_events
    (blood_unit_id, from_status, to_status, patient_id,
     performed_by, performed_by_id, reason, details)
  values
    (p_unit.id, p_unit.status, p_to_status, p_patient_id,
     coalesce(v_name, 'Blood bank'), auth.uid(),
     nullif(trim(coalesce(p_reason, '')), ''), coalesce(p_details, '{}'::jsonb));
end;
$$;

-- Receive a unit, from a supplier or a walking-panel collection. It lands in
-- quarantine whatever screening it arrives with: releasing it is a separate,
-- deliberate act (record_blood_unit_screening).
create or replace function public.receive_blood_unit(
  p_donation_number text,
  p_component       text,
  p_abo             text,
  p_rh              text,
  p_volume_ml       numeric,
  p_collected_at    timestamptz default now(),
  p_expires_at      timestamptz default null,
  p_is_fresh        boolean default false,
  p_location_code   text default 'bloodbank',
  p_donor_id        uuid default null,
  p_supplier_ref    text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_number   text := nullif(trim(coalesce(p_donation_number, '')), '');
  v_location text := coalesce(nullif(trim(coalesce(p_location_code, '')), ''), 'bloodbank');
  v_expires  timestamptz;
  v_unit     public.blood_units;
begin
  if not public.has_permission('manage_blood_bank') then
    raise exception 'You do not have permission to manage the blood bank.' using errcode = '42501';
  end if;
  if v_number is null then
    raise exception 'Enter the donation number.' using errcode = '22023';
  end if;
  if p_volume_ml is null or p_volume_ml <= 0 then
    raise exception 'Enter the volume in mL.' using errcode = '22023';
  end if;
  if exists (
    select 1 from public.blood_units
     where lower(trim(donation_number)) = lower(v_number)
  ) then
    raise exception 'Unit % is already in the registry.', v_number using errcode = '23505';
  end if;
  if not exists (
    select 1 from public.stock_locations
     where code = v_location and is_active
  ) then
    raise exception 'There is no active location %.', v_location using errcode = 'P0002';
  end if;

  v_expires := coalesce(
    p_expires_at,
    public.blood_default_expiry(p_component, coalesce(p_is_fresh, false), p_collected_at)
  );
  if v_expires <= now() then
    raise exception 'Unit % has already expired.', v_number using errcode = '22023';
  end if;

  insert into public.blood_units
    (donation_number, component, abo, rh, is_fresh, volume_ml,
     collected_at, expires_at, status, location_code, donor_id, supplier_ref)
  values
    (v_number, p_component, p_abo, p_rh, coalesce(p_is_fresh, false), p_volume_ml,
     p_collected_at, v_expires, 'quarantine', v_location, p_donor_id,
     nullif(trim(coalesce(p_supplier_ref, '')), ''))
  returning * into v_unit;

  -- from_status is null: this is the unit's first event.
  insert into public.blood_unit_events
    (blood_unit_id, from_status, to_status, performed_by, performed_by_id, reason)
  select v_unit.id, null, 'quarantine',
         coalesce((select name from public.profiles where id = auth.uid()), 'Blood bank'),
         auth.uid(),
         case when p_donor_id is not null then 'Collected' else 'Received' end;

  return v_unit.id;
end;
$$;

-- Record the screening panel. The unit is released to available only when
-- every mandatory assay is non-reactive; a reactive one is discarded outright
-- and never returns to stock.
create or replace function public.record_blood_unit_screening(
  p_blood_unit_id uuid,
  p_screening     jsonb
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_unit   public.blood_units;
  v_status text;
begin
  if not public.has_permission('manage_blood_bank') then
    raise exception 'You do not have permission to manage the blood bank.' using errcode = '42501';
  end if;

  select * into v_unit from public.blood_units where id = p_blood_unit_id for update;
  if not found then
    raise exception 'Unit % was not found.', p_blood_unit_id using errcode = 'P0002';
  end if;
  if v_unit.status not in ('quarantine', 'available') then
    raise exception 'Unit % is %, so its screening can no longer be set.',
      v_unit.donation_number, v_unit.status using errcode = 'P0001';
  end if;

  if exists (
    select 1
      from unnest(array['hiv', 'hbsag', 'hcv', 'syphilis', 'malaria']) as assay
     where coalesce(p_screening -> assay ->> 'result', '') = 'reactive'
  ) then
    v_status := 'discarded';
    perform public.record_blood_unit_event(
      v_unit, v_status, 'Reactive screening', null, p_screening);
    update public.blood_units
       set screening = p_screening, status = v_status,
           discarded_at = now(), discard_reason = 'reactiveScreening',
           updated_at = now()
     where id = v_unit.id;
    return v_status;
  end if;

  v_status := case
    when public.blood_screening_complete(p_screening) then 'available'
    else 'quarantine'
  end;
  if v_status <> v_unit.status then
    perform public.record_blood_unit_event(
      v_unit, v_status, 'Screening complete', null, p_screening);
  end if;
  update public.blood_units
     set screening = p_screening, status = v_status, updated_at = now()
   where id = v_unit.id;
  return v_status;
end;
$$;

-- Discard a unit: expired, out of cold chain, broken, or reactive. Terminal.
create or replace function public.discard_blood_unit(
  p_blood_unit_id uuid,
  p_reason        text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_unit   public.blood_units;
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
begin
  if not public.has_permission('manage_blood_bank') then
    raise exception 'You do not have permission to manage the blood bank.' using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'Say why the unit is being discarded.' using errcode = '22023';
  end if;

  select * into v_unit from public.blood_units where id = p_blood_unit_id for update;
  if not found then
    raise exception 'Unit % was not found.', p_blood_unit_id using errcode = 'P0002';
  end if;
  if v_unit.status in ('discarded', 'transfused') then
    raise exception 'Unit % is already %.', v_unit.donation_number, v_unit.status
      using errcode = 'P0001';
  end if;

  perform public.record_blood_unit_event(v_unit, 'discarded', v_reason);
  update public.blood_units
     set status = 'discarded', discarded_at = now(), discard_reason = v_reason,
         reserved_for_patient_id = null, updated_at = now()
   where id = v_unit.id;
end;
$$;

-- Discard everything past its use-by. Runs as the sweep, so it does not ask
-- for a permission the scheduler does not hold; a unit already issued to a
-- patient is left alone, because the bedside checks its own expiry and a
-- silent discard would erase what was hung.
create or replace function public.expire_blood_units()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_unit  public.blood_units;
  v_count integer := 0;
begin
  for v_unit in
    select * from public.blood_units
     where status in ('quarantine', 'available', 'reserved', 'crossmatched', 'returned')
       and public.blood_unit_use_by(component, expires_at, thawed_at) <= now()
     for update
  loop
    insert into public.blood_unit_events
      (blood_unit_id, from_status, to_status, performed_by, reason)
    values (v_unit.id, v_unit.status, 'discarded', 'Expiry sweep', 'expired');
    update public.blood_units
       set status = 'discarded', discarded_at = now(), discard_reason = 'expired',
           reserved_for_patient_id = null, updated_at = now()
     where id = v_unit.id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

comment on function public.expire_blood_units() is
  'Discards units past their use-by. Hourly under pg_cron; otherwise run when the blood bank opens.';

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('expire-blood-units')
      where exists (select 1 from cron.job where jobname = 'expire-blood-units');
    perform cron.schedule('expire-blood-units', '0 * * * *',
                          $cron$select public.expire_blood_units();$cron$);
  else
    raise notice 'pg_cron is not installed; call expire_blood_units() when the blood bank opens.';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 8. What is on the shelf
-- ---------------------------------------------------------------------------
create or replace view public.blood_stock_summary
with (security_invoker = true) as
  select location_code,
         component,
         abo,
         rh,
         is_fresh,
         count(*) filter (where status = 'available')                as available,
         count(*) filter (where status = 'quarantine')               as in_quarantine,
         count(*) filter (where status in ('reserved', 'crossmatched')) as held,
         count(*) filter (where status = 'issued')                   as issued,
         min(public.blood_unit_use_by(component, expires_at, thawed_at))
           filter (where status = 'available')                       as next_expiry
    from public.blood_units
   where status not in ('discarded', 'transfused')
   group by location_code, component, abo, rh, is_fresh;

comment on view public.blood_stock_summary is
  'What is on the shelf, by location, component and group. security_invoker, so it obeys blood_units'' policy.';
