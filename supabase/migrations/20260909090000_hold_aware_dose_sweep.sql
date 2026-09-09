-- Migration: 20260909090000_hold_aware_dose_sweep.sql
-- Description: Stop announcing doses for orders that are not active.
--
-- sweep_medication_doses() judged outstanding work from the occurrence status
-- alone. That is wrong, and the reason is a detail of how holds are recorded:
-- putting an order on hold does NOT rewrite the occurrence rows that were
-- already generated for it. MedicationScheduler only assigns 'held' when it
-- generates a slot (medication_scheduler_service.dart, _statusForSlot), and
-- occurrences written before the hold keep 'scheduled' until the order is
-- resumed, at which point the ones falling inside the hold window are
-- backfilled to held. See the "Resuming medication autofills past scheduled
-- occurrences during hold duration to HELD" case in
-- test/medication_on_hold_guard_test.dart.
--
-- So for the whole duration of a hold - which is exactly the period during
-- which nobody should be giving the drug - its pending doses sit in the table
-- looking indistinguishable from live ones, and the sweep announced them. The
-- resulting notification tells a nurse to administer a medication that a
-- clinician deliberately paused, and that the app itself refuses to record
-- (MedicationOnHoldException). An alert that instructs an action the system
-- will then block is worse than no alert: it costs attention and teaches staff
-- that the notifications are wrong.
--
-- On this deployment at the time of writing, 31 of the 37 pending occurrences
-- inside the sweep window belonged to on-hold orders. The overwhelming
-- majority of what this function was about to announce should never have been
-- announced.
--
-- The fix gates both branches on the parent order being active. 'active' is
-- stated positively rather than excluding onHold, because draft, completed,
-- discontinued and cancelled orders are equally not grounds to give a drug,
-- and a status added to the enum later should default to silence.
--
-- Doses already announced before this migration stay in their recipients'
-- inboxes; there is no unsend, and no attempt is made to invent one.

create or replace function public.sweep_medication_doses(
  p_due_horizon   interval default '15 minutes',
  p_overdue_grace interval default '30 minutes',
  p_lookback      interval default '12 hours'
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_recipients uuid[];
  v_sent       integer := 0;
  v_late       integer;
  r            record;
begin
  v_recipients := public.responders_with_permission('administer_medication');
  if array_length(v_recipients, 1) is null then
    -- Nobody can give a drug right now. Worth knowing, but not worth failing.
    raise notice 'sweep_medication_doses: no staff hold administer_medication';
    return 0;
  end if;

  -- (a) Coming due within the horizon, and not yet late enough to be overdue.
  for r in
    select o.id,
           o.patient_id,
           o.encounter_id,
           o.dose,
           o.dose_unit,
           o.route,
           m.medication_name,
           p.name as patient_name
      from public.medication_occurrences o
      join public.medication_orders m on m.id = o.medication_order_id
      left join public.patients p on p.id = o.patient_id
     where o.status in ('scheduled', 'due')
       and m.status = 'active'
       and o.scheduled_date_time <= now() + p_due_horizon
       and o.scheduled_date_time >= now() - p_overdue_grace
       and o.scheduled_date_time >  now() - p_lookback
  loop
    v_sent := v_sent + public.notify_users(
      p_recipients    => v_recipients,
      p_category      => 'dose_due',
      p_severity      => 'info',
      p_title         => 'Dose due: ' || r.medication_name,
      p_body          => r.dose || ' ' || r.dose_unit || ', ' || r.route
                         || ' - ' || coalesce(r.patient_name, 'patient') || '.',
      -- One announcement per scheduled dose, ever. The sweep runs every five
      -- minutes and would otherwise re-announce the same dose three times
      -- before it is even due.
      p_dedupe_suffix => r.id::text,
      p_patient_id    => r.patient_id,
      p_encounter_id  => r.encounter_id,
      p_source_table  => 'medication_occurrences',
      p_source_id     => r.id,
      p_action_route  => '/encounter-details?encounterId=' || r.encounter_id::text
    );
  end loop;

  -- (b) Past the grace period and still not given.
  for r in
    select o.id,
           o.patient_id,
           o.encounter_id,
           o.dose,
           o.dose_unit,
           o.route,
           o.scheduled_date_time,
           m.medication_name,
           p.name as patient_name
      from public.medication_occurrences o
      join public.medication_orders m on m.id = o.medication_order_id
      left join public.patients p on p.id = o.patient_id
     where o.status in ('scheduled', 'due')
       and m.status = 'active'
       and o.scheduled_date_time < now() - p_overdue_grace
       and o.scheduled_date_time > now() - p_lookback
  loop
    -- Stated in elapsed minutes rather than a clock time: the server's
    -- timezone is not the ward's, and "overdue by 45 min" cannot be misread
    -- the way "due 14:30" can.
    v_late := greatest(
      0,
      floor(extract(epoch from now() - r.scheduled_date_time) / 60)::integer
    );

    v_sent := v_sent + public.notify_users(
      p_recipients    => v_recipients,
      p_category      => 'dose_overdue',
      p_severity      => 'warning',
      p_title         => 'Dose overdue: ' || r.medication_name,
      p_body          => 'Overdue by ' || v_late || ' min - ' || r.dose || ' '
                         || r.dose_unit || ', ' || r.route || ' for '
                         || coalesce(r.patient_name, 'patient') || '.',
      p_dedupe_suffix => r.id::text,
      p_patient_id    => r.patient_id,
      p_encounter_id  => r.encounter_id,
      p_source_table  => 'medication_occurrences',
      p_source_id     => r.id,
      p_action_route  => '/encounter-details?encounterId=' || r.encounter_id::text
    );
  end loop;

  return v_sent;
end;
$$;

comment on function public.sweep_medication_doses is
  'Announces doses coming due and doses past their grace period, for active '
  'orders only. Idempotent per occurrence; refuses to look further back than '
  'p_lookback.';
