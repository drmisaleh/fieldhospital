-- Migration: 20260916600000_blood_crossmatch_and_issue.sql
-- Description: Crossmatch, reserve, issue and return (docs/blood-bank-design.md
-- phase 3). Units stop being stock and start being held for a named patient.
--
-- Phase 1 gave a bag an identity and phase 2 made compatibility decidable.
-- Neither could hold a unit for anyone: blood_units.reserved_for_patient_id
-- existed and nothing ever set it. This is the path from shelf to bedside.
--
--   - blood_crossmatches: one row per unit tested against one patient's
--     specimen. Never updated - a repeat crossmatch is a new row - and it
--     carries the specimen's own clock.
--   - A crossmatch specimen is good for 72 hours. A patient transfused or
--     pregnant within three months can form new antibodies quickly, and in a
--     field hospital that is most of them, so the short window is the default
--     rather than the exception. When it lapses the units fall back to
--     available: releasing them is the safe failure, holding them is not.
--   - issue_blood_unit is the gate. Five things must hold, and each failure
--     names itself rather than surfacing as a constraint violation.
--   - Without a confirmed group (the two-sample rule, phase 2) a patient may
--     still be given the universal options - O negative red cells, AB plasma
--     - and nothing else. That is what makes the rule survivable in an
--     emergency without weakening it.
--   - The 30-minute rule: a unit out of controlled storage and not started
--     within 30 minutes is returned or discarded. return_blood_unit refuses a
--     late return rather than quietly putting warm blood back on the shelf.
--
-- issue_blood is a separate permission from manage_blood_bank so a facility
-- that issues from a ward fridge can grant it to nursing without also handing
-- over the power to book units in and discard them.

-- ---------------------------------------------------------------------------
-- 1. Permission
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['issue_blood']) as code
),
updated_at = now()
where id in ('admin', 'labTech');

-- ---------------------------------------------------------------------------
-- 2. How long a crossmatch specimen is good for
-- ---------------------------------------------------------------------------
create or replace function public.blood_specimen_validity()
returns interval language sql immutable as $$ select interval '72 hours' $$;

create or replace function public.blood_issue_window()
returns interval language sql immutable as $$ select interval '30 minutes' $$;

comment on function public.blood_specimen_validity() is
  'How long a crossmatch specimen stays valid: 72 hours.';
comment on function public.blood_issue_window() is
  'How long an issued unit may be out of controlled storage before it cannot be returned: 30 minutes.';

-- ---------------------------------------------------------------------------
-- 3. blood_crossmatches
-- ---------------------------------------------------------------------------
create table if not exists public.blood_crossmatches (
  id                    uuid primary key default gen_random_uuid(),
  blood_unit_id         uuid not null references public.blood_units (id),
  patient_id            uuid not null references public.patients (id),
  specimen_id           text not null,
  specimen_collected_at timestamptz not null,
  compatible            boolean not null,
  method                text,
  performed_by          text not null,
  performed_by_id       uuid,
  performed_at          timestamptz not null default now(),
  notes                 text,
  constraint blood_crossmatches_specimen_check
    check (length(trim(specimen_id)) > 0)
);

create index if not exists blood_crossmatches_unit_idx
  on public.blood_crossmatches (blood_unit_id, performed_at desc);
create index if not exists blood_crossmatches_patient_idx
  on public.blood_crossmatches (patient_id, performed_at desc);

comment on table public.blood_crossmatches is
  'One unit tested against one patient specimen. Never updated: a repeat crossmatch is a new row.';

alter table public.blood_crossmatches enable row level security;

drop policy if exists blood_crossmatches_select on public.blood_crossmatches;
create policy blood_crossmatches_select on public.blood_crossmatches
  for select using (public.has_permission('access_blood_bank'));

create or replace function public.blood_crossmatches_append_only()
returns trigger language plpgsql as $$
begin
  raise exception 'blood_crossmatches is append-only; record a new crossmatch instead.'
    using errcode = '42501';
end;
$$;

drop trigger if exists blood_crossmatches_no_update on public.blood_crossmatches;
create trigger blood_crossmatches_no_update
  before update or delete on public.blood_crossmatches
  for each row execute function public.blood_crossmatches_append_only();

-- The crossmatch a unit is currently held on, if it is still in date.
create or replace view public.blood_current_crossmatch
with (security_invoker = true) as
  select distinct on (x.blood_unit_id)
         x.blood_unit_id,
         x.patient_id,
         x.specimen_id,
         x.specimen_collected_at,
         x.specimen_collected_at + public.blood_specimen_validity() as specimen_valid_until,
         x.compatible,
         x.performed_at
    from public.blood_crossmatches x
   where x.compatible
   order by x.blood_unit_id, x.performed_at desc;

comment on view public.blood_current_crossmatch is
  'The latest compatible crossmatch per unit, with the specimen''s expiry.';

-- ---------------------------------------------------------------------------
-- 4. Holding a unit
-- ---------------------------------------------------------------------------

-- Hold an available unit for a patient, before it is crossmatched.
create or replace function public.reserve_blood_unit(
  p_blood_unit_id uuid,
  p_patient_id    uuid
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_unit public.blood_units;
begin
  if not public.has_permission('manage_blood_bank') then
    raise exception 'You do not have permission to manage the blood bank.' using errcode = '42501';
  end if;

  select * into v_unit from public.blood_units where id = p_blood_unit_id for update;
  if not found then
    raise exception 'Unit % was not found.', p_blood_unit_id using errcode = 'P0002';
  end if;
  if v_unit.status <> 'available' then
    raise exception 'Unit % is %, so it cannot be reserved.',
      v_unit.donation_number, v_unit.status using errcode = 'P0001';
  end if;
  if public.blood_unit_use_by(v_unit.component, v_unit.expires_at, v_unit.thawed_at) <= now() then
    raise exception 'Unit % is past its use-by.', v_unit.donation_number using errcode = 'P0001';
  end if;

  perform public.record_blood_unit_event(v_unit, 'reserved', 'Reserved', p_patient_id);
  update public.blood_units
     set status = 'reserved', reserved_for_patient_id = p_patient_id, updated_at = now()
   where id = v_unit.id;
end;
$$;

-- Release a held unit back to the shelf.
create or replace function public.release_blood_unit(
  p_blood_unit_id uuid,
  p_reason        text default null
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_unit public.blood_units;
begin
  if not public.has_permission('manage_blood_bank') then
    raise exception 'You do not have permission to manage the blood bank.' using errcode = '42501';
  end if;

  select * into v_unit from public.blood_units where id = p_blood_unit_id for update;
  if not found then
    raise exception 'Unit % was not found.', p_blood_unit_id using errcode = 'P0002';
  end if;
  if v_unit.status not in ('reserved', 'crossmatched') then
    raise exception 'Unit % is %, so there is nothing to release.',
      v_unit.donation_number, v_unit.status using errcode = 'P0001';
  end if;

  perform public.record_blood_unit_event(
    v_unit, 'available', coalesce(p_reason, 'Released'), v_unit.reserved_for_patient_id);
  update public.blood_units
     set status = 'available', reserved_for_patient_id = null, updated_at = now()
   where id = v_unit.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Crossmatching
-- ---------------------------------------------------------------------------
create or replace function public.record_crossmatch(
  p_blood_unit_id         uuid,
  p_patient_id            uuid,
  p_specimen_id           text,
  p_specimen_collected_at timestamptz,
  p_compatible            boolean,
  p_method                text default null,
  p_notes                 text default null
)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_unit     public.blood_units;
  v_specimen text := nullif(trim(coalesce(p_specimen_id, '')), '');
  v_name     text;
  v_id       uuid;
begin
  if not (public.has_permission('manage_blood_bank')
          or public.has_permission('enter_lab_results')) then
    raise exception 'You do not have permission to record a crossmatch.' using errcode = '42501';
  end if;
  if v_specimen is null then
    raise exception 'Name the specimen this crossmatch used.' using errcode = '22023';
  end if;
  if p_specimen_collected_at is null then
    raise exception 'Say when the specimen was drawn.' using errcode = '22023';
  end if;
  if p_specimen_collected_at + public.blood_specimen_validity() <= now() then
    raise exception 'Specimen % is older than %; draw a fresh one.',
      v_specimen, public.blood_specimen_validity() using errcode = 'P0001';
  end if;

  select * into v_unit from public.blood_units where id = p_blood_unit_id for update;
  if not found then
    raise exception 'Unit % was not found.', p_blood_unit_id using errcode = 'P0002';
  end if;
  if v_unit.status not in ('available', 'reserved', 'crossmatched') then
    raise exception 'Unit % is %, so it cannot be crossmatched.',
      v_unit.donation_number, v_unit.status using errcode = 'P0001';
  end if;
  if v_unit.reserved_for_patient_id is not null
     and v_unit.reserved_for_patient_id <> p_patient_id then
    raise exception 'Unit % is already held for another patient.',
      v_unit.donation_number using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = auth.uid();
  insert into public.blood_crossmatches
    (blood_unit_id, patient_id, specimen_id, specimen_collected_at,
     compatible, method, performed_by, performed_by_id, notes)
  values
    (v_unit.id, p_patient_id, v_specimen, p_specimen_collected_at,
     p_compatible, nullif(trim(coalesce(p_method, '')), ''),
     coalesce(v_name, 'Laboratory'), auth.uid(),
     nullif(trim(coalesce(p_notes, '')), ''))
  returning id into v_id;

  if p_compatible then
    perform public.record_blood_unit_event(
      v_unit, 'crossmatched', 'Crossmatch compatible', p_patient_id);
    update public.blood_units
       set status = 'crossmatched', reserved_for_patient_id = p_patient_id,
           updated_at = now()
     where id = v_unit.id;
  else
    -- An incompatible unit is not this patient's, so it goes back to the
    -- shelf rather than sitting held against a crossmatch that failed.
    perform public.record_blood_unit_event(
      v_unit, 'available', 'Crossmatch incompatible', p_patient_id);
    update public.blood_units
       set status = 'available', reserved_for_patient_id = null, updated_at = now()
     where id = v_unit.id;
  end if;

  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Issue: the gate
-- ---------------------------------------------------------------------------
create or replace function public.issue_blood_unit(
  p_blood_unit_id uuid,
  p_patient_id    uuid,
  p_destination   text default null
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_unit      public.blood_units;
  v_xm        public.blood_current_crossmatch;
  v_group     public.patient_confirmed_group;
  v_check     record;
  v_universal boolean;
begin
  if not public.has_permission('issue_blood') then
    raise exception 'You do not have permission to issue blood.' using errcode = '42501';
  end if;

  select * into v_unit from public.blood_units where id = p_blood_unit_id for update;
  if not found then
    raise exception 'Unit % was not found.', p_blood_unit_id using errcode = 'P0002';
  end if;

  -- 1. Held for this patient, and crossmatched.
  if v_unit.status <> 'crossmatched' then
    raise exception 'Unit % is %, not crossmatched.',
      v_unit.donation_number, v_unit.status using errcode = 'P0001';
  end if;
  if v_unit.reserved_for_patient_id is distinct from p_patient_id then
    raise exception 'Unit % is held for another patient.',
      v_unit.donation_number using errcode = 'P0001';
  end if;

  -- 2. In date, and screened.
  if public.blood_unit_use_by(v_unit.component, v_unit.expires_at, v_unit.thawed_at) <= now() then
    raise exception 'Unit % is past its use-by.', v_unit.donation_number using errcode = 'P0001';
  end if;
  if not public.blood_screening_complete(v_unit.screening) then
    raise exception 'Unit % has not completed screening.',
      v_unit.donation_number using errcode = 'P0001';
  end if;

  -- 3. The crossmatch specimen is still in date.
  select * into v_xm from public.blood_current_crossmatch where blood_unit_id = v_unit.id;
  if not found or v_xm.patient_id <> p_patient_id then
    raise exception 'Unit % has no compatible crossmatch for this patient.',
      v_unit.donation_number using errcode = 'P0001';
  end if;
  if v_xm.specimen_valid_until <= now() then
    raise exception 'The crossmatch specimen for unit % expired at %; draw a fresh one.',
      v_unit.donation_number, v_xm.specimen_valid_until using errcode = 'P0001';
  end if;

  -- 4. Compatible with the patient's confirmed group. Without one, only the
  --    universal options may go out - which is the two-sample rule doing its
  --    work rather than being waived.
  select * into v_group from public.patient_confirmed_group where patient_id = p_patient_id;
  if not found then
    v_universal := (v_unit.component in ('prbc', 'wholeBlood')
                      and v_unit.abo = 'o' and v_unit.rh = 'negative')
                or (v_unit.component in ('ffp', 'cryoprecipitate')
                      and v_unit.abo = 'ab');
    if not v_universal then
      raise exception
        'This patient has no confirmed group (two agreeing samples are needed), '
        'so only O negative red cells or AB plasma may be issued.'
        using errcode = 'P0001';
    end if;
  else
    select * into v_check from public.check_blood_compatibility(
      v_unit.component, v_group.abo, v_group.rh, v_unit.abo, v_unit.rh,
      public.patient_childbearing_potential(p_patient_id));
    if not v_check.allowed then
      raise exception '%', v_check.reason using errcode = 'P0001';
    end if;
  end if;

  -- 5. Out it goes, and the clock starts.
  perform public.record_blood_unit_event(
    v_unit, 'issued', coalesce(nullif(trim(coalesce(p_destination, '')), ''), 'Issued'),
    p_patient_id);
  update public.blood_units
     set status = 'issued', issued_at = now(), updated_at = now()
   where id = v_unit.id;
end;
$$;

comment on function public.issue_blood_unit(uuid, uuid, text) is
  'Issues a crossmatched unit to the patient it is held for, after five checks. Starts the 30-minute clock.';

-- ---------------------------------------------------------------------------
-- 7. Return: the 30-minute rule
-- ---------------------------------------------------------------------------
create or replace function public.return_blood_unit(
  p_blood_unit_id uuid,
  p_reason        text default null
)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_unit public.blood_units;
  v_out  interval;
begin
  if not (public.has_permission('issue_blood')
          or public.has_permission('manage_blood_bank')) then
    raise exception 'You do not have permission to return blood.' using errcode = '42501';
  end if;

  select * into v_unit from public.blood_units where id = p_blood_unit_id for update;
  if not found then
    raise exception 'Unit % was not found.', p_blood_unit_id using errcode = 'P0002';
  end if;
  if v_unit.status <> 'issued' then
    raise exception 'Unit % is %, so it cannot be returned.',
      v_unit.donation_number, v_unit.status using errcode = 'P0001';
  end if;

  v_out := now() - coalesce(v_unit.issued_at, now());

  -- Out too long, or expired while it was out: it does not go back on the
  -- shelf. Warm blood that looks fine is exactly what this rule is for.
  if v_out > public.blood_issue_window()
     or public.blood_unit_use_by(v_unit.component, v_unit.expires_at, v_unit.thawed_at) <= now() then
    perform public.record_blood_unit_event(
      v_unit, 'discarded', 'coldChainExcursion', v_unit.reserved_for_patient_id);
    update public.blood_units
       set status = 'discarded', discarded_at = now(),
           discard_reason = 'coldChainExcursion',
           reserved_for_patient_id = null, updated_at = now()
     where id = v_unit.id;
    return 'discarded';
  end if;

  -- Back within the window: it returns to the shelf, and its crossmatch is
  -- not carried over - the next patient gets their own.
  --
  -- The event's to_status is 'available', not 'returned', because
  -- blood_units.status is the cached head of this ledger and the two must not
  -- diverge. That the unit came back is carried by the reason. The 'returned'
  -- value stays in the vocabulary for a facility that quarantines returns
  -- rather than reshelving them; nothing writes it today.
  perform public.record_blood_unit_event(
    v_unit, 'available', coalesce(p_reason, 'Returned'), v_unit.reserved_for_patient_id);
  update public.blood_units
     set status = 'available', reserved_for_patient_id = null,
         issued_at = null, updated_at = now()
   where id = v_unit.id;
  return 'available';
end;
$$;

comment on function public.return_blood_unit(uuid, text) is
  'Returns an issued unit: to the shelf inside the 30-minute window, discarded outside it.';
