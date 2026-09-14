-- Migration: 20260914000000_medication_prescriptions.sql
-- Description: Prescriptions, for OPD visits and medicines to take home at
-- discharge, beside the MAR.
--
-- A medication order was always something given here: it gets dose slots
-- (medication_occurrences), the dose sweep announces them, and the pharmacy
-- keeps the ward supplied. A prescription is taken at home instead. It has
-- no dose slots, raises no dose alerts, and is supplied once, as a
-- take-home dispense (dispense_medication_order with kind 'takeHome'), or
-- filled outside.
--
--   - order_kind: 'administered' (every order until now, and the default)
--     or 'prescription'.
--   - supply_source: for a prescription, 'pharmacy' or 'outside'; null for
--     an administered order.
--   - sweep_medication_doses: announces doses for administered orders only.
--     The app never writes dose slots for a prescription; this makes sure a
--     stray one could not page a nurse about a dose taken at home. The body
--     is 20260909140000's, with that one condition added to each branch.

alter table public.medication_orders
  add column if not exists order_kind text not null default 'administered',
  add column if not exists supply_source text;

alter table public.medication_orders
  drop constraint if exists medication_orders_order_kind_check;
alter table public.medication_orders
  add constraint medication_orders_order_kind_check
  check (order_kind in ('administered', 'prescription'));

alter table public.medication_orders
  drop constraint if exists medication_orders_supply_source_check;
alter table public.medication_orders
  add constraint medication_orders_supply_source_check
  check (supply_source is null
         or (order_kind = 'prescription' and supply_source in ('pharmacy', 'outside')));

comment on column public.medication_orders.order_kind is
  'administered: given here and charted on the MAR. prescription: taken at home (OPD, or take-home at discharge); no dose slots, supplied once.';
comment on column public.medication_orders.supply_source is
  'For a prescription, who supplies it: pharmacy or outside. Null for an administered order.';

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
       and m.order_kind = 'administered'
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
      p_action_route  => '/encounters/' || r.encounter_id::text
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
       and m.order_kind = 'administered'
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
      p_action_route  => '/encounters/' || r.encounter_id::text
    );
  end loop;

  return v_sent;
end;
$$;

comment on function public.sweep_medication_doses is
  'Announces doses coming due and doses past their grace period, for active '
  'administered orders only (never a prescription, taken at home). Idempotent '
  'per occurrence; refuses to look further back than p_lookback.';
