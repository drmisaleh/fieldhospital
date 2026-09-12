-- Migration: 20260912400000_pharmacy_discharge.sql
-- Description: The pharmacy hears about patients going home, so it can
-- supply their take-home medicines (docs/pharmacy-portal-design.md §5,
-- phase 5).
--
--   - notify_pharmacy_on_discharge_order: when a disposition order that
--     sends the patient out of hospital (discharge home, left against
--     medical advice, referral, OPD follow-up) is placed or changed while
--     open, dispense_medication holders get one pharmacy_discharge
--     notification per order, saying how many take-home medicines it lists.
--     The disposition is read with ordered_disposition (20260911030000),
--     the same way the discharge reads it.
--   - Take-home supplies themselves need nothing new: they are
--     dispense_medication_order with kind 'takeHome', which a discharge does
--     not prevent, because discharging leaves the medication orders as they
--     are.
--   - An index on dispense_events by encounter, for the portal's take-home
--     lookups and the consumption report's ward totals.

create index if not exists dispense_events_encounter_idx
  on public.dispense_events (encounter_id, dispensed_at);

create or replace function public.notify_pharmacy_on_discharge_order()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_disposition text;
  v_patient     text;
  v_meds        jsonb;
  v_count       integer;
begin
  if new.category <> 'disposition' then
    return new;
  end if;
  if lower(coalesce(new.status, '')) in ('executed', 'completed', 'cancelled', 'discontinued') then
    return new;
  end if;

  v_disposition := public.ordered_disposition(new.details);
  if v_disposition not in ('dischargeHome', 'leftAgainstMedicalAdvice', 'referToHospital', 'scheduleOpd') then
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;
  v_meds := new.details -> 'takeHomeMedications';
  v_count := case when jsonb_typeof(v_meds) = 'array' then jsonb_array_length(v_meds) else 0 end;

  perform public.notify_users(
    p_recipients    => public.users_with_permission('dispense_medication'),
    p_category      => 'pharmacy_discharge',
    p_severity      => case when new.priority::text in ('stat', 'emergency', 'urgent') then 'warning' else 'info' end,
    p_title         => 'Going home: ' || coalesce(v_patient, 'a patient'),
    p_body          => case
                         when v_count > 0 then v_count || ' take-home medicine'
                              || case when v_count = 1 then '' else 's' end
                              || ' on the discharge order.'
                         else 'No take-home medicines are listed; check whether any are needed.'
                       end,
    -- One per order: a later edit to the same order is not news.
    p_dedupe_suffix => new.id::text,
    p_patient_id    => new.patient_id,
    p_encounter_id  => new.encounter_id,
    p_source_table  => 'actions',
    p_source_id     => new.id,
    p_action_route  => '/pharmacy-portal'
  );
  return new;
end;
$$;

comment on function public.notify_pharmacy_on_discharge_order is
  'Tells the pharmacy (dispense_medication) when a patient is ordered to leave hospital, for their take-home medicines.';

drop trigger if exists actions_notify_pharmacy_discharge on public.actions;
create trigger actions_notify_pharmacy_discharge
  after insert or update of status, details on public.actions
  for each row
  execute function public.notify_pharmacy_on_discharge_order();
