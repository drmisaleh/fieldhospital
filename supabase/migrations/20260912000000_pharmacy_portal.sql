-- Migration: 20260912000000_pharmacy_portal.sql
-- Description: The pharmacy portal's permission, and a notification to the
-- pharmacy for every new or changed prescription
-- (docs/pharmacy-portal-design.md, phase 1).
--
--   - access_pharmacy_portal opens /pharmacy-portal, the hospital-wide queue
--     of active prescriptions. Granted to the pharmacist role and to admin
--     (which holds the full set by definition).
--   - notify_pharmacy_on_medication_order tells everyone holding that
--     permission when a prescription goes live: on insert when it is born
--     active or on hold, and on the move out of draft when a staged plan is
--     committed. A regimen change is a new order row with a parent
--     (modify_medication_order_atomic), so it arrives as "Changed
--     prescription". Blood products are the blood bank's, not the
--     pharmacy's, and are skipped.
--   - One notification per order per recipient (the dedupe suffix is the
--     order id), and never to the prescriber who is also a pharmacist
--     (notify_users skips the acting user).
-- Phase 2 moves the recipients to verify_medication_order, once that
-- permission exists.

-- ---------------------------------------------------------------------------
-- 1. Permission. array_agg(distinct ...) keeps this idempotent.
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['access_pharmacy_portal']) as code
),
updated_at = now()
where id in ('pharmacist', 'admin');

-- The pharmacist role is not a system role, so a facility may have deleted
-- or renamed it. Say so rather than fail: the permission can be granted to
-- whichever role runs the pharmacy from the roles screen.
do $$
begin
  if not exists (
    select 1 from public.roles
     where 'access_pharmacy_portal' = any (permissions)
       and id <> 'admin'
  ) then
    raise notice 'No role other than admin holds access_pharmacy_portal; grant it to the pharmacy''s role.';
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 2. New and changed prescriptions -> the pharmacy.
-- ---------------------------------------------------------------------------
create or replace function public.notify_pharmacy_on_medication_order()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient  text;
  v_severity text;
  v_title    text;
begin
  -- Only an order that is live now. A draft belongs to a plan still being
  -- written and is announced when the plan is committed.
  if new.status not in ('active', 'onHold') then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status <> 'draft' then
    return new;
  end if;
  if coalesce(new.therapy_category, 'medication') = 'bloodProduct' then
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;
  v_patient := coalesce(v_patient, 'a patient');

  -- As for lab and imaging orders, urgency is a warning, not a critical
  -- alert; a one-time (STAT) dose counts as urgent.
  v_severity := case
    when new.priority::text in ('stat', 'emergency', 'urgent')
      or new.schedule ->> 'kind' = 'oneTime' then 'warning'
    else 'info'
  end;

  v_title := case when new.parent_order_id is null
                  then 'New prescription: '
                  else 'Changed prescription: '
             end || new.medication_name;

  perform public.notify_users(
    p_recipients    => public.users_with_permission('access_pharmacy_portal'),
    p_category      => 'pharmacy_order',
    p_severity      => v_severity,
    p_title         => v_title,
    p_body          => 'For ' || v_patient || ' - '
                       || trim(coalesce(new.dose, '') || ' ' || coalesce(new.unit, ''))
                       || ' ' || coalesce(new.route, '') || ', '
                       || new.priority::text || ' priority.',
    p_dedupe_suffix => new.id::text,
    p_patient_id    => new.patient_id,
    p_encounter_id  => new.encounter_id,
    p_source_table  => 'medication_orders',
    p_source_id     => new.id,
    p_action_route  => '/pharmacy-portal'
  );
  return new;
end;
$$;

comment on function public.notify_pharmacy_on_medication_order is
  'Tells the pharmacy (access_pharmacy_portal) about each prescription as it goes live.';

drop trigger if exists medication_orders_notify_pharmacy on public.medication_orders;
create trigger medication_orders_notify_pharmacy
  after insert or update of status on public.medication_orders
  for each row
  execute function public.notify_pharmacy_on_medication_order();
