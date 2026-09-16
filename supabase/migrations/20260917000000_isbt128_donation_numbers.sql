-- Migration: 20260917000000_isbt128_donation_numbers.sql
-- Description: Donation numbers are stored in one shape, whoever wrote them.
--
-- The bags carry ISBT 128, so a donation number reaches the app three ways:
-- scanned off the DIN barcode ('=A999922123456'), typed off the eye-readable
-- line ('A9999 22 123456'), or typed as a plain number by a facility that does
-- not use the standard. The client canonicalises all three (Isbt128.canonical)
-- before it ever reaches here, but the client is not the only thing that can
-- call these functions, and a donation number that differs only by a space is
-- a bag the bedside cannot find.
--
-- So the server folds whitespace out too. Case is left alone: the unique
-- index already folds it, and rewriting a facility's own capitalisation would
-- be a change to their data for no gain.

-- ---------------------------------------------------------------------------
-- 1. One shape for what is already here
-- ---------------------------------------------------------------------------
do $$
declare
  v_fixed integer;
begin
  update public.blood_units
     set donation_number = regexp_replace(trim(donation_number), '\s+', '', 'g')
   where donation_number <> regexp_replace(trim(donation_number), '\s+', '', 'g');
  get diagnostics v_fixed = row_count;
  if v_fixed > 0 then
    raise notice 'Donation numbers with stray whitespace, folded: %.', v_fixed;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 2. And for everything written from here on
-- ---------------------------------------------------------------------------
create or replace function public.blood_donation_number(p_raw text)
returns text
language sql
immutable
as $$
  select nullif(regexp_replace(trim(coalesce(p_raw, '')), '\s+', '', 'g'), '');
$$;

comment on function public.blood_donation_number(text) is
  'A donation number in the one shape it is stored in: trimmed, with all whitespace removed.';

-- As 20260916400000, with the number folded on the way in. Everything else is
-- unchanged.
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
  v_number   text := public.blood_donation_number(p_donation_number);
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

  insert into public.blood_unit_events
    (blood_unit_id, from_status, to_status, performed_by, performed_by_id, reason)
  select v_unit.id, null, 'quarantine',
         coalesce((select name from public.profiles where id = auth.uid()), 'Blood bank'),
         auth.uid(),
         case when p_donor_id is not null then 'Collected' else 'Received' end;

  return v_unit.id;
end;
$$;
