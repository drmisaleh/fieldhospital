-- Every critical alert is answered, and asked again until it is.
--
-- A critical laboratory result has been acknowledged only with what the
-- clinician will do, and re-raised every thirty minutes until somebody does
-- (20261221200004). Every other critical alert - a critical observation, a
-- critical imaging finding - was acknowledged by one bare tap, by anyone it
-- reached, which also stopped its escalation; and it was never raised again
-- (the 2026-10-09 review). An SpO2 of 78% acknowledged by a nurse on another
-- ward stopped the alert for everyone, with nothing said about what was done.
--
--   1. guard_critical_acknowledgement: every critical alert is acknowledged
--      through acknowledge_critical_result, with what will be done.
--   2. acknowledge_critical_result: for any alert. It answers this person's
--      other copies of the same event; an imaging finding's answer is kept
--      on the order, as a laboratory result's is.
--   3. notify_on_critical_vital: the encounter's attending is told too,
--      whether or not on the roster now - the patient's own doctor, not only
--      whoever is on duty.
--   4. sweep_critical_alerts, every five minutes: a critical observation or
--      imaging finding nobody has answered alerts the same people again,
--      every thirty minutes, for a day - until somebody answers it, the
--      finding is signed off, a later critical reading of the same visit is
--      answered, or the visit closes.
--
-- DATABASE IMPACT
--   functions  guard_critical_acknowledgement, acknowledge_critical_result,
--              notify_on_critical_vital replaced; sweep_critical_alerts new
--   cron       critical-alerts-sweep, every five minutes
--   tables / data / RLS / indexes  none

-- 1. ------------------------------------------------------------------------

create or replace function public.guard_critical_acknowledgement()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- Changed (20261225400000): every critical alert, not only a laboratory
  -- result's.
  if old.acknowledged_at is null
     and new.acknowledged_at is not null
     and new.severity = 'critical'
     and current_user in ('authenticated', 'anon') then
    raise exception 'A critical alert is acknowledged with what you will do about it.'
      using errcode = '42501', hint = 'action_required';
  end if;
  return new;
end;
$$;

-- 2. ------------------------------------------------------------------------

create or replace function public.acknowledge_critical_result(p_notification_id uuid, p_action text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_note    public.notifications;
  v_action  text := nullif(btrim(coalesce(p_action, '')), '');
  v_order   uuid;
  v_name    text;
  v_now     timestamptz := now();
begin
  select * into v_note from public.notifications where id = p_notification_id for update;
  if not found or v_note.recipient_id is distinct from auth.uid() then
    raise exception 'That alert is not yours to acknowledge.' using errcode = '42501';
  end if;
  if v_action is null then
    raise exception 'Say what you will do about this alert.' using errcode = '22023', hint = 'action_required';
  end if;
  if v_note.acknowledged_at is not null then
    return;
  end if;

  if v_note.source_table = 'lab_results' then
    select action_id into v_order from public.lab_results where id = v_note.source_id;
  elsif v_note.source_table = 'actions' then
    -- Added (20261225400000): an imaging finding's order.
    select id into v_order from public.actions
     where id = v_note.source_id and category = 'radiology';
  end if;
  select name into v_name from public.profiles where id = auth.uid();

  -- This alert, and this person's other copies of the same event - its
  -- escalation, a re-alert, the same order's other critical values: they
  -- have answered for it.
  update public.notifications
     set acknowledged_at = v_now,
         read_at = coalesce(read_at, v_now),
         acknowledged_note = v_action
   where recipient_id = auth.uid()
     and acknowledged_at is null
     and severity = 'critical'
     and (id = v_note.id
          or (v_note.source_id is not null
              and source_table is not distinct from v_note.source_table
              and source_id = v_note.source_id)
          or (v_order is not null and v_note.source_table = 'lab_results'
              and source_table = 'lab_results'
              and source_id in (select id from public.lab_results where action_id = v_order)));

  if v_order is not null then
    update public.actions
       set details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
             'criticalAcknowledgements',
             coalesce(details -> 'criticalAcknowledgements', '[]'::jsonb) || jsonb_build_array(
               jsonb_build_object('at', v_now, 'by', coalesce(v_name, 'Staff'),
                                  'byId', auth.uid(), 'action', v_action))
           ),
           updated_at = v_now
     where id = v_order;
  end if;
end;
$$;

-- 3. ------------------------------------------------------------------------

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
    -- Changed (20261225400000): the encounter's attending as well as the
    -- clinicians on duty.
    p_recipients    => (
      select coalesce(array_agg(distinct x), '{}'::uuid[])
        from unnest(
               public.responders_with_permission('enter_progress_note')
               || array[(select e.attending_id from public.encounters e
                           join public.profiles p on p.id = e.attending_id and p.is_active
                          where e.id = new.encounter_id)]
             ) as x
       where x is not null
    ),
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

-- 4. ------------------------------------------------------------------------

create or replace function public.sweep_critical_alerts(p_every interval default interval '30 minutes')
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sent   integer := 0;
  v_bucket text := floor(extract(epoch from now()) / extract(epoch from p_every))::bigint::text;
  v_mins   integer := greatest(1, floor(extract(epoch from p_every) / 60)::integer);
  r        record;
begin
  for r in
    -- Each critical observation or imaging finding alerted in the last day,
    -- with whom it first reached.
    select n.source_table, n.source_id, n.category,
           min(n.created_at) as first_at,
           (array_agg(n.title order by n.created_at))[1] as title,
           (array_agg(n.body order by n.created_at))[1] as body,
           (array_agg(n.patient_id order by n.created_at))[1] as patient_id,
           (array_agg(n.encounter_id order by n.created_at))[1] as encounter_id,
           (array_agg(n.action_route order by n.created_at))[1] as action_route,
           array_agg(distinct n.recipient_id) as recipients
      from public.notifications n
     where n.category in ('critical_vital', 'imaging_critical')
       and n.severity = 'critical'
       and n.source_id is not null
       and n.created_at > now() - interval '24 hours'
       and n.title not like 'Still unanswered - %'
     group by n.source_table, n.source_id, n.category
  loop
    continue when r.first_at > now() - p_every;

    -- Somebody has answered it.
    continue when exists (
      select 1 from public.notifications a
       where a.source_table is not distinct from r.source_table
         and a.source_id = r.source_id
         and a.acknowledged_at is not null);

    -- The visit has closed.
    continue when r.encounter_id is not null and public.encounter_is_closed(r.encounter_id);

    if r.category = 'critical_vital' then
      -- A later critical reading of the same visit has been answered: that
      -- answer covers this one.
      continue when exists (
        select 1 from public.notifications a
         where a.category = 'critical_vital'
           and a.encounter_id = r.encounter_id
           and a.created_at > r.first_at
           and a.acknowledged_at is not null);
    else
      -- The finding has been signed off, or answered on the order.
      continue when exists (
        select 1 from public.actions x
         where x.id = r.source_id
           and (coalesce(x.details ->> 'resultReviewedAt', '') <> ''
                or jsonb_array_length(coalesce(x.details -> 'criticalAcknowledgements', '[]'::jsonb)) > 0));
    end if;

    v_sent := v_sent + public.notify_users(
      p_recipients    => r.recipients,
      p_category      => r.category,
      p_severity      => 'critical',
      p_title         => 'Still unanswered - ' || r.title,
      p_body          => 'Nobody has said what is being done about this for over ' || v_mins
                         || ' min. ' || coalesce(r.body, ''),
      p_dedupe_suffix => r.source_id::text || ':' || v_bucket,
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

comment on function public.sweep_critical_alerts(interval) is
  'Re-alerts a critical observation or imaging finding nobody has answered, every 30 minutes for a day.';

revoke execute on function public.sweep_critical_alerts(interval) from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('critical-alerts-sweep')
      where exists (select 1 from cron.job where jobname = 'critical-alerts-sweep');
    perform cron.schedule('critical-alerts-sweep', '*/5 * * * *',
                          $cron$select public.sweep_critical_alerts();$cron$);
  else
    raise notice 'pg_cron is not installed; sweep_critical_alerts() is installed but not scheduled.';
  end if;
end $$;
