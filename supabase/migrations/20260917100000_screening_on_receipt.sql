-- Migration: 20260917100000_screening_on_receipt.sql
-- Description: A unit may arrive already tested, or arrive needing testing.
--
-- 20260916400000 put every unit into quarantine on receipt and made
-- record_blood_unit_screening the only way out. That is right for blood this
-- hospital collects - fresh whole blood off the walking panel cannot arrive
-- pre-screened, because we are the ones who drew it. It is wrong for a unit
-- that arrives from a supplier with its results on the paperwork: the
-- technician receives the bag, then immediately retypes five answers they
-- were handed, purely to unlock it. That is not a check, it is a box someone
-- learns to click through, and a safety screen people are trained to click
-- through is worse than no screen because it still looks like a control.
--
-- The rule does not move: all five assays non-reactive before a unit can be
-- reached for. What changes is who may assert them and in how many steps.
--
--   - receive_blood_unit takes the screening it arrived with. Complete and
--     non-reactive, and the unit is received straight onto the shelf, with
--     the ledger saying it was the supplier who tested it.
--   - screening_source records which it was, so a unit released on someone
--     else's certificate is never indistinguishable from one this laboratory
--     tested itself.
--   - A reactive result on arrival is not received at all. Booking in a bag
--     that is already known to be positive, only to discard it, puts it in
--     the fridge for the length of one transaction and in the registry for
--     good.
--   - Partial results still mean quarantine. Arriving with three of five is
--     the same as arriving with none: not yet usable.

-- ---------------------------------------------------------------------------
-- 1. Who did the testing
-- ---------------------------------------------------------------------------
alter table public.blood_units
  add column if not exists screening_source text;

do $$
begin
  alter table public.blood_units
    add constraint blood_units_screening_source_check
    check (screening_source is null or screening_source in ('onSite', 'supplier'));
exception when duplicate_object then null;
end $$;

comment on column public.blood_units.screening_source is
  'Who ran the screening this unit was released on: this laboratory, or the supplier it arrived from.';

-- Everything already on the shelf was screened here, because until now there
-- was no other way for it to have got there.
update public.blood_units
   set screening_source = 'onSite'
 where screening_source is null
   and public.blood_screening_complete(screening);

-- ---------------------------------------------------------------------------
-- 2. Receiving, with or without results in hand
-- ---------------------------------------------------------------------------
-- The signature gains two parameters, so this is a new function rather than a
-- replacement: the old one has to go, or both would exist and a call could
-- resolve to either.
drop function if exists public.receive_blood_unit(
  text, text, text, text, numeric, timestamptz, timestamptz, boolean, text, uuid, text);

create or replace function public.receive_blood_unit(
  p_donation_number  text,
  p_component        text,
  p_abo              text,
  p_rh               text,
  p_volume_ml        numeric,
  p_collected_at     timestamptz default now(),
  p_expires_at       timestamptz default null,
  p_is_fresh         boolean default false,
  p_location_code    text default 'bloodbank',
  p_donor_id         uuid default null,
  p_supplier_ref     text default null,
  -- The results the bag arrived with, in the same shape
  -- record_blood_unit_screening takes. Null for blood collected here.
  p_screening        jsonb default null,
  p_screening_source text default 'supplier'
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_number   text := public.blood_donation_number(p_donation_number);
  v_location text := coalesce(nullif(trim(coalesce(p_location_code, '')), ''), 'bloodbank');
  v_expires  timestamptz;
  v_unit     public.blood_units;
  v_screen   jsonb := coalesce(p_screening, '{}'::jsonb);
  v_complete boolean := public.blood_screening_complete(v_screen);
  v_status   text;
  v_source   text;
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

  -- A bag known to be positive is turned away at the door.
  if exists (
    select 1
      from unnest(array['hiv', 'hbsag', 'hcv', 'syphilis', 'malaria']) as assay
     where coalesce(v_screen -> assay ->> 'result', '') = 'reactive'
  ) then
    raise exception
      'Unit % arrived with a reactive screening result and cannot be received.',
      v_number using errcode = 'P0001';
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

  -- Complete and clean means the shelf; anything less means quarantine,
  -- including arriving with three of the five.
  v_status := case when v_complete then 'available' else 'quarantine' end;
  v_source := case
    when not v_complete then null
    when coalesce(p_screening_source, 'supplier') = 'onSite' then 'onSite'
    else 'supplier'
  end;

  insert into public.blood_units
    (donation_number, component, abo, rh, is_fresh, volume_ml,
     collected_at, expires_at, status, location_code, donor_id, supplier_ref,
     screening, screening_source)
  values
    (v_number, p_component, p_abo, p_rh, coalesce(p_is_fresh, false), p_volume_ml,
     p_collected_at, v_expires, v_status, v_location, p_donor_id,
     nullif(trim(coalesce(p_supplier_ref, '')), ''), v_screen, v_source)
  returning * into v_unit;

  insert into public.blood_unit_events
    (blood_unit_id, from_status, to_status, performed_by, performed_by_id, reason)
  select v_unit.id, null, v_status,
         coalesce((select name from public.profiles where id = auth.uid()), 'Blood bank'),
         auth.uid(),
         case
           when v_complete and v_source = 'supplier'
             then 'Received, screened by the supplier'
                  || coalesce(' (' || nullif(trim(coalesce(p_supplier_ref, '')), '') || ')', '')
           when v_complete then 'Received, already screened'
           when p_donor_id is not null then 'Collected'
           else 'Received'
         end;

  return v_unit.id;
end;
$$;

comment on function public.receive_blood_unit(
  text, text, text, text, numeric, timestamptz, timestamptz, boolean, text,
  uuid, text, jsonb, text) is
  'Books a unit in. Arrives on the shelf when it comes with a complete, non-reactive panel; otherwise into quarantine. A reactive result is refused at the door.';

-- ---------------------------------------------------------------------------
-- 3. Screening done here says so
-- ---------------------------------------------------------------------------
-- record_blood_unit_screening is this laboratory's own work by definition, so
-- a unit it releases is marked onSite even if it arrived with a partial
-- panel from somewhere else.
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
           screening_source = 'onSite',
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
     set screening = p_screening, status = v_status,
         screening_source = case when v_status = 'available' then 'onSite' end,
         updated_at = now()
   where id = v_unit.id;
  return v_status;
end;
$$;
