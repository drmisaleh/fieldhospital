-- Migration: 20260909140000_canonical_encounter_deep_links.sql
-- Description: Point notification deep links at the encounter route the app
--   actually uses.
--
-- The producers emitted '/encounter-details?encounterId=...', and immediate
-- triage emitted '/er-portal?encounterId=...'. Both render EncounterDetailView
-- and both are parsed correctly by LocationSubject, so nothing was visibly
-- broken - but neither is the route the application navigates to. Every
-- context.go() for an encounter in lib/ui uses '/encounters/:encounterId'
-- (vitals_form_view.dart, anthropometrics_form_view.dart, patient_detail_view
-- for its record sub-routes), and '/encounter-details' has no call site in the
-- UI at all. Its only consumer was this feature.
--
-- That matters more here than it would in ordinary navigation code, because
-- action_route is not code: it is a column, written once per notification and
-- kept for as long as the row lives. A legacy route retired next quarter would
-- take every historical notification's deep link with it, and the failure
-- would surface as a clinician tapping an alert and landing nowhere. Deep
-- links that outlive the code that wrote them should name the canonical route.
--
-- The four producers are reproduced from their deployed definitions with only
-- the route expression changed - including the active-order gate added in
-- 20260909090000, which stays.
--
-- Existing rows are rewritten at the bottom. This is safe where the wholesale
-- backfills warned about elsewhere are not: it touches only a text column that
-- no trigger watches, so it cannot fan anything out.

create or replace function public.notify_on_action_lifecycle()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient  text;
  v_label    text;
  v_perm     text;
  v_orderer  uuid;
  v_severity text;
  v_old      text;
  v_new      text;
begin
  if new.category not in ('laboratory', 'radiology') then
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;
  v_patient := coalesce(v_patient, 'a patient');

  if new.category = 'laboratory' then
    v_label := 'Lab';
    v_perm  := 'enter_lab_results';
  else
    v_label := 'Imaging';
    v_perm  := 'upload_imaging';
  end if;

  -- Urgency carries through to the inbox. 'critical' is reserved for the
  -- acknowledgement-required alerts of a later phase, so the ceiling here is
  -- 'warning': a stat order is urgent, but it is not an unacknowledged
  -- critical potassium.
  v_severity := case
    when new.priority in ('stat', 'emergency', 'urgent') then 'warning'
    else 'info'
  end;

  -- A. Order placed -> whoever fulfils that department's work.
  if tg_op = 'INSERT' then
    perform public.notify_users(
      p_recipients    => public.users_with_permission(v_perm),
      p_category      => case new.category
                           when 'laboratory' then 'lab_order'
                           else 'radiology_order'
                         end,
      p_severity      => v_severity,
      p_title         => v_label || ' request: ' || new.title,
      p_body          => 'For ' || v_patient || ' - ' || new.priority::text || ' priority.',
      p_dedupe_suffix => new.id::text,
      p_patient_id    => new.patient_id,
      p_encounter_id  => new.encounter_id,
      p_source_table  => 'actions',
      p_source_id     => new.id,
      p_action_route  => case new.category
                           when 'laboratory' then '/lab-portal'
                           else '/radiology-portal'
                         end
    );
    return new;
  end if;

  -- B. Result posted -> the clinician who ordered it.
  --
  -- Fires on the transition into a terminal status, not on every update, so
  -- that correcting a report afterwards does not re-alert. The dedupe suffix
  -- is the action id alone for the same reason: one "your result is back" per
  -- order.
  v_old := lower(coalesce(old.status, ''));
  v_new := lower(coalesce(new.status, ''));

  if v_new in ('completed', 'reported', 'reviewed') and v_old <> v_new then
    v_orderer := public.try_uuid(new.requested_by_id);
    if v_orderer is null then
      return new;
    end if;

    perform public.notify_users(
      p_recipients    => array[v_orderer],
      p_category      => case new.category
                           when 'laboratory' then 'lab_result'
                           else 'radiology_result'
                         end,
      p_severity      => v_severity,
      p_title         => v_label || ' result ready: ' || new.title,
      p_body          => v_patient || ' - ' || new.title || ' is ' || v_new || '.',
      p_dedupe_suffix => new.id::text,
      p_patient_id    => new.patient_id,
      p_encounter_id  => new.encounter_id,
      p_source_table  => 'actions',
      p_source_id     => new.id,
      p_action_route  => '/encounters/' || new.encounter_id::text
    );
  end if;

  return new;
end;
$$;

create or replace function public.notify_on_critical_vital()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient text;
begin
  if not new.is_critical then
    return new;
  end if;

  -- Already announced when it was first recorded. Correcting an unrelated
  -- field on a reading that was critical all along is not a new event.
  if tg_op = 'UPDATE' and coalesce(old.is_critical, false) then
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;

  perform public.notify_users(
    p_recipients    => public.responders_with_permission('enter_progress_note'),
    p_category      => 'critical_vital',
    p_severity      => 'critical',
    p_title         => 'Critical observation: ' || coalesce(v_patient, 'a patient'),
    p_body          => coalesce(
                         new.critical_summary,
                         'A recorded observation is outside critical limits.'
                       ),
    -- The reading itself. A patient who breaches again an hour later is a new
    -- row and therefore a new alert, which is the intent - a second critical
    -- reading is a second event, not a repeat of the first.
    p_dedupe_suffix => new.id::text,
    p_patient_id    => new.patient_id,
    p_encounter_id  => new.encounter_id,
    p_source_table  => 'vitals',
    p_source_id     => new.id,
    p_action_route  => '/encounters/' || new.encounter_id::text
  );

  return new;
end;
$$;

create or replace function public.notify_on_immediate_triage()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient text;
begin
  if new.triage_level is distinct from 'immediate'::public.er_triage_level then
    return new;
  end if;

  if tg_op = 'UPDATE'
     and old.triage_level is not distinct from 'immediate'::public.er_triage_level then
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;

  perform public.notify_users(
    p_recipients    => public.responders_with_permission('access_er_portal'),
    p_category      => 'triage_immediate',
    p_severity      => 'warning',
    p_title         => 'Immediate triage: ' || coalesce(v_patient, 'a patient'),
    p_body          => 'Triaged immediate in the emergency department.',
    p_dedupe_suffix => new.id::text,
    p_patient_id    => new.patient_id,
    p_encounter_id  => new.id,
    p_source_table  => 'encounters',
    p_source_id     => new.id,
    p_action_route  => '/encounters/' || new.id::text
  );

  return new;
end;
$$;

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

-- ---------------------------------------------------------------------------
-- Rewrite the links already stored. Both legacy forms carry the encounter id
-- in the query string, so the existing value supplies the replacement.
-- ---------------------------------------------------------------------------
update public.notifications
   set action_route = '/encounters/' || encounter_id::text
 where encounter_id is not null
   and (action_route like '/encounter-details?encounterId=%'
        or action_route like '/er-portal?encounterId=%');
