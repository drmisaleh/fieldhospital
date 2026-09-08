-- Migration: 20260908190000_notifications_phase3.sql
-- Description: Phase 3 - the time-based sources. Medication doses coming due
--   and running late, and escalation of critical alerts nobody has taken on.
--
-- Everything in phases 1 and 2 hangs off a write: a result is posted, an
-- observation is recorded, a patient is triaged. These two do not. Nothing
-- writes a row at the moment a dose becomes due, and nothing writes a row at
-- the moment an alert has gone unacknowledged for too long - the event is the
-- passage of time itself, so it needs something that wakes up and looks.
--
-- Both sweeps are plain functions, scheduled separately at the bottom. That
-- split is deliberate: the functions can be called by hand to test, to catch
-- up after an outage, or with different windows, and they install cleanly on a
-- database where pg_cron is not available at all.
--
-- ===========================================================================
-- OPERATIONAL WARNING - read before enabling on a database with history
-- ===========================================================================
-- Both sweeps deliberately refuse to look further back than p_lookback
-- (default 12 hours). Without that floor, the first run on this deployment
-- would announce every pending dose ever scheduled and escalate every
-- unacknowledged critical alert in the table - a burst of hundreds of
-- notifications, each blocking, to every clinician at once.
--
-- The floor means the first run only ever considers today's work. If you
-- genuinely want to sweep further back, pass a wider p_lookback deliberately
-- and know how many rows it will match first:
--
--   select count(*) from public.medication_occurrences
--    where status in ('scheduled', 'due')
--      and scheduled_date_time > now() - interval '7 days';
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- 1. Doses due and doses late.
--
--    'scheduled' and 'due' are the only pending states; the other seven
--    (administered, held, refused, omitted, notGiven, cancelled, expired) all
--    mean a human has already decided something, and a decided dose is not
--    outstanding work.
--
--    Neither of these is 'critical' severity. A missed dose matters, but
--    raising a blocking acknowledgement for every late paracetamol across a
--    ward is precisely how staff learn to dismiss blocking dialogs without
--    reading them - which is what would then happen to the critical
--    observation alert that shares the mechanism. The severity ceiling here is
--    'warning' on purpose.
-- ---------------------------------------------------------------------------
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
  'Announces doses coming due and doses past their grace period. Idempotent '
  'per occurrence; refuses to look further back than p_lookback.';

-- ---------------------------------------------------------------------------
-- 2. Escalation.
--
--    A critical alert that nobody acknowledges is the failure mode the whole
--    acknowledgement mechanism exists to catch. Everyone it reached might be
--    scrubbed in, off the floor, or looking at a tablet that died.
--
--    Escalation widens the audience rather than routing upwards: there is no
--    supervisor relation in this schema, and inventing one from role names
--    would be a guess. It goes to every holder of enter_progress_note,
--    on duty or not - a superset of the original recipients.
-- ---------------------------------------------------------------------------
create or replace function public.escalate_unacknowledged(
  p_after    interval default '15 minutes',
  p_lookback interval default '12 hours'
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_recipients uuid[];
  v_sent       integer := 0;
  v_minutes    integer;
  r            record;
begin
  v_recipients := public.users_with_permission('enter_progress_note');
  if array_length(v_recipients, 1) is null then
    return 0;
  end if;

  v_minutes := greatest(1, floor(extract(epoch from p_after) / 60)::integer);

  for r in
    select distinct on (n.source_table, n.source_id)
           n.source_table,
           n.source_id,
           n.patient_id,
           n.encounter_id,
           n.title,
           n.body,
           n.action_route
      from public.notifications n
     where n.severity = 'critical'
       -- Never escalate an escalation: that is an unbounded loop dressed up
       -- as urgency.
       and n.category <> 'critical_escalation'
       and n.acknowledged_at is null
       and n.source_id is not null
       and n.created_at < now() - p_after
       and n.created_at > now() - p_lookback
       -- If any recipient acknowledged it, the event is being handled. The
       -- others' unacknowledged copies are not a second emergency.
       and not exists (
         select 1
           from public.notifications a
          where a.source_table is not distinct from n.source_table
            and a.source_id = n.source_id
            and a.acknowledged_at is not null
       )
     order by n.source_table, n.source_id, n.created_at
  loop
    v_sent := v_sent + public.notify_users(
      p_recipients    => v_recipients,
      p_category      => 'critical_escalation',
      p_severity      => 'critical',
      p_title         => 'Unacknowledged: ' || r.title,
      p_body          => 'No one has acknowledged this after ' || v_minutes
                         || ' min. ' || coalesce(r.body, ''),
      -- Keyed on the originating event, so an alert escalates exactly once no
      -- matter how many unacknowledged copies of it exist or how often the
      -- sweep runs.
      p_dedupe_suffix => coalesce(r.source_table, 'unknown') || ':'
                         || r.source_id::text,
      p_patient_id    => r.patient_id,
      p_encounter_id  => r.encounter_id,
      p_source_table  => r.source_table,
      p_source_id     => r.source_id,
      p_action_route  => r.action_route
    );
  end loop;

  return v_sent;
end;
$$;

comment on function public.escalate_unacknowledged is
  'Re-raises critical alerts nobody has acknowledged, to every able clinician. '
  'Escalates each originating event at most once.';

-- ---------------------------------------------------------------------------
-- 3. Scheduling.
--
--    Guarded end to end. pg_cron may not be enabled on this project, and on
--    Supabase it is enabled from the dashboard (Database -> Extensions) or by
--    a role this migration may not be running as. A missing extension must
--    leave the two functions above installed and working rather than aborting
--    the migration - they can be scheduled later, or driven externally.
-- ---------------------------------------------------------------------------
do $$
begin
  begin
    create extension if not exists pg_cron;
  exception when others then
    raise notice 'pg_cron could not be created here (%). Enable it from the '
                 'Supabase dashboard, then run the cron.schedule calls at the '
                 'bottom of this migration by hand.', sqlerrm;
  end;

  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    -- Five minutes is chosen against the horizon and grace above: every dose
    -- is seen at least twice inside its 15-minute due window, and no clinician
    -- waits more than five minutes past a threshold to hear about it.
    perform cron.schedule(
      'notifications-dose-sweep',
      '*/5 * * * *',
      $job$ select public.sweep_medication_doses(); $job$
    );

    perform cron.schedule(
      'notifications-escalation-sweep',
      '*/5 * * * *',
      $job$ select public.escalate_unacknowledged(); $job$
    );

    raise notice 'Scheduled notifications-dose-sweep and '
                 'notifications-escalation-sweep every 5 minutes.';
  else
    raise notice 'pg_cron absent: sweep_medication_doses() and '
                 'escalate_unacknowledged() are installed but NOT scheduled.';
  end if;
end;
$$;

-- To stop either sweep without dropping anything:
--   select cron.unschedule('notifications-dose-sweep');
--   select cron.unschedule('notifications-escalation-sweep');
--
-- To see what a run would do before trusting it, call the function directly -
-- it returns the number of notifications it created:
--   select public.sweep_medication_doses();
--   select public.escalate_unacknowledged();
