-- A critical laboratory result is followed until somebody has acted on it.
--
--   1. The alert goes to the patient's own team first: whoever ordered the
--      test and the encounter's attending. Only when neither is an active
--      user does it go to every prescriber on duty, as before - forty
--      alerts for one potassium teach people to dismiss them.
--   2. A critical alert is acknowledged with what the clinician will do
--      (acknowledge_critical_result), kept on the alert and on the order.
--      Acknowledging it by a bare column write is refused: escalation
--      stopped as soon as anyone acknowledged, so the acknowledgement must
--      mean something.
--   3. The laboratory's own phone call: read-back is required, it is
--      accepted only on an order that has a critical value, and each call
--      is kept in criticalCallbacks rather than written over the last.
--   4. sweep_critical_lab_results, every five minutes: a critical result
--      with no call-back logged after thirty minutes reminds the laboratory,
--      and one nobody has acknowledged or signed off alerts the team again,
--      every thirty minutes, until somebody does. escalate_unacknowledged
--      still widens it once to everyone who writes notes.

alter table public.notifications
  add column if not exists acknowledged_note text;

-- The order's histories are written by these functions only.
create or replace function public.lab_order_server_keys()
returns text[]
language sql
immutable
as $$
  select array[
    -- The specimen (advance_lab_specimen, reject_lab_specimen, start_lab_run).
    'collectedAt', 'collectedBy', 'collectedById', 'collectedNotes',
    'sentAt', 'sentBy', 'sentById', 'sentNotes',
    'receivedAt', 'receivedBy', 'receivedById', 'receivedNotes',
    'redrawnAt',
    'rejectedAt', 'rejectedBy', 'rejectedById', 'rejectionReason', 'rejectionNotes',
    'rejectionHistory',
    'processingStartedAt', 'processingStartedBy', 'processingStartedById',
    -- The critical call-back and its acknowledgement (record_lab_critical_
    -- callback, acknowledge_critical_result).
    'criticalCallbackTo', 'criticalCallbackAt', 'criticalCallbackBy', 'criticalCallbackById',
    'criticalCallbackReadBack', 'criticalCallbackNotes', 'criticalCallbacks',
    'criticalAcknowledgements',
    -- The results (record_lab_results, record_outside_lab_results).
    'testResults', 'result', 'technicianNotes', 'preliminaryTests', 'incompleteTests',
    'completedAt', 'completedBy', 'completedById',
    'resultsEnteredAt', 'resultsEnteredBy', 'resultsEnteredById',
    'isExternal', 'externalFacility', 'externalCollectedAt',
    -- Corrections and the second check (20261221200001).
    'correctedAt', 'correctedBy', 'correctedById', 'correctionReason', 'corrections',
    'secondCheckDue', 'secondCheckedAt', 'secondCheckedBy', 'secondCheckedById'
  ]
$$;

-- 1. The patient's team -------------------------------------------------------

create or replace function public.lab_critical_recipients(p_action_id uuid)
returns uuid[]
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_team uuid[];
begin
  select coalesce(array_agg(distinct p.id), '{}'::uuid[])
    into v_team
    from public.actions a
    left join public.encounters e on e.id = a.encounter_id
    join public.profiles p
      on p.id in (public.try_uuid(a.requested_by_id), e.attending_id)
   where a.id = p_action_id
     and p.is_active;
  if cardinality(v_team) > 0 then
    return v_team;
  end if;
  return public.responders_with_permission('create_clinical_plan');
end;
$$;

revoke execute on function public.lab_critical_recipients(uuid) from public, anon, authenticated;

create or replace function public.notify_on_critical_lab_result()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
begin
  for r in
    select n.action_id,
           -- The entry's first critical row stands for it: the alert's
           -- source, and its dedupe key.
           (array_agg(n.id order by n.id))[1] as first_id,
           string_agg(
             n.component_name || ' ' || n.text_value
               || coalesce(' ' || nullif(btrim(n.unit), ''), '')
               || case when n.numeric_value is null then ' (critical)'
                       when n.flag = 'critical_low' then ' (critical low)'
                       else ' (critical high)' end,
             ' · ' order by n.component_name
           ) as summary
      from new_rows n
     where n.flag in ('critical_low', 'critical_high')
       and not n.is_external
     group by n.action_id
  loop
    perform public.notify_users(
      p_recipients    => public.lab_critical_recipients(r.action_id),
      p_category      => 'lab_critical',
      p_severity      => 'critical',
      p_title         => 'Critical result: ' || coalesce(p.name, 'a patient')
                         || ' - ' || a.title,
      p_body          => r.summary,
      p_dedupe_suffix => r.first_id::text,
      p_patient_id    => a.patient_id,
      p_encounter_id  => a.encounter_id,
      p_source_table  => 'lab_results',
      p_source_id     => r.first_id,
      p_action_route  => '/encounters/' || a.encounter_id::text || '/orders'
    )
      from public.actions a
      left join public.patients p on p.id = a.patient_id
     where a.id = r.action_id;
  end loop;
  return null;
end;
$$;

-- 2. Acknowledged with what will be done ---------------------------------------

create or replace function public.guard_critical_acknowledgement()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if old.acknowledged_at is null
     and new.acknowledged_at is not null
     and new.severity = 'critical'
     and new.source_table = 'lab_results'
     and current_user in ('authenticated', 'anon') then
    raise exception 'A critical result is acknowledged with what you will do about it.'
      using errcode = '42501', hint = 'action_required';
  end if;
  return new;
end;
$$;

drop trigger if exists notifications_guard_critical_acknowledgement on public.notifications;
create trigger notifications_guard_critical_acknowledgement
  before update of acknowledged_at on public.notifications
  for each row execute function public.guard_critical_acknowledgement();

create or replace function public.acknowledge_critical_result(
  p_notification_id uuid,
  p_action          text
)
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
    raise exception 'Say what you will do about this result.' using errcode = '22023', hint = 'action_required';
  end if;
  if v_note.acknowledged_at is not null then
    return;
  end if;

  if v_note.source_table = 'lab_results' then
    select action_id into v_order from public.lab_results where id = v_note.source_id;
  end if;
  select name into v_name from public.profiles where id = auth.uid();

  -- This alert, and this person's other copies for the same order: they
  -- have answered for it.
  update public.notifications
     set acknowledged_at = v_now,
         read_at = coalesce(read_at, v_now),
         acknowledged_note = v_action
   where recipient_id = auth.uid()
     and acknowledged_at is null
     and severity = 'critical'
     and (id = v_note.id
          or (v_order is not null and source_table = 'lab_results'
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

revoke execute on function public.acknowledge_critical_result(uuid, text) from public, anon;
grant execute on function public.acknowledge_critical_result(uuid, text) to authenticated, service_role;

-- 3. The laboratory's call ---------------------------------------------------------

create or replace function public.record_lab_critical_callback(
  p_action_id uuid,
  p_recipient_name text,
  p_read_back_confirmed boolean,
  p_notes text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action public.actions;
  v_name   text;
  v_now    timestamptz := now();
  v_to     text := nullif(trim(coalesce(p_recipient_name, '')), '');
  v_notes  text := nullif(trim(coalesce(p_notes, '')), '');
begin
  if v_to is null then
    raise exception 'Recipient clinician or nurse name is required.' using errcode = '22023';
  end if;
  if p_read_back_confirmed is not true then
    raise exception 'A critical value is phoned through with the value read back.'
      using errcode = '22023', hint = 'read_back';
  end if;

  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That request no longer exists.' using errcode = 'P0002';
  end if;
  if v_action.category <> 'laboratory' then
    raise exception 'Only a laboratory request has critical callbacks.' using errcode = '22023';
  end if;
  if not public.has_permission('enter_lab_results') then
    raise exception 'Recording a critical value callback is the laboratory''s to record.'
      using errcode = '42501';
  end if;
  if not public.lab_result_is_critical(v_action.id) then
    raise exception 'This request has no critical value to phone through.'
      using errcode = 'P0001', hint = 'not_critical';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  update public.actions
     set updated_at = v_now,
         details    = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'criticalCallbackAt', v_now,
           'criticalCallbackBy', coalesce(v_name, 'Staff'),
           'criticalCallbackById', auth.uid(),
           'criticalCallbackTo', v_to,
           'criticalCallbackReadBack', true,
           'criticalCallbackNotes', v_notes,
           'criticalCallbacks', coalesce(details -> 'criticalCallbacks', '[]'::jsonb) || jsonb_build_array(
             jsonb_build_object('at', v_now, 'by', coalesce(v_name, 'Staff'), 'byId', auth.uid(),
                                'to', v_to, 'readBack', true, 'notes', v_notes))
         )
   where id = v_action.id;
end;
$$;

-- 4. Followed until handled -----------------------------------------------------------

create or replace function public.sweep_critical_lab_results(p_every interval default '30 minutes')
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
    select a.id, a.patient_id, a.encounter_id, a.title, a.details,
           p.name as patient_name,
           c.first_id, c.first_at
      from public.actions a
      join lateral (
        select (array_agg(l.id order by l.created_at))[1] as first_id,
               min(l.created_at) as first_at
          from public.lab_results l
         where l.action_id = a.id
           and l.flag in ('critical_low', 'critical_high')
           and not l.is_external
           and l.created_at > now() - interval '24 hours'
      ) c on c.first_id is not null
      left join public.patients p on p.id = a.patient_id
     where a.category = 'laboratory'
       and c.first_at < now() - p_every
       and public.lab_result_is_critical(a.id)
  loop
    -- The laboratory has not logged its phone call.
    if coalesce(r.details ->> 'criticalCallbackAt', '') = '' then
      v_sent := v_sent + public.notify_users(
        p_recipients    => public.responders_with_permission('enter_lab_results'),
        p_category      => 'lab_callback_due',
        p_severity      => 'warning',
        p_title         => 'Call-back not logged: ' || coalesce(r.patient_name, 'a patient') || ' - ' || r.title,
        p_body          => 'A critical value has been on the chart for over ' || v_mins
                           || ' min with no call-back logged. Phone it through and log it.',
        p_dedupe_suffix => r.id::text || ':' || v_bucket,
        p_patient_id    => r.patient_id,
        p_encounter_id  => r.encounter_id,
        p_source_table  => 'actions',
        p_source_id     => r.id,
        p_action_route  => '/lab'
      );
    end if;

    -- Nobody on the team has said what they will do, nor signed it off.
    if coalesce(r.details ->> 'resultReviewedAt', '') = ''
       and jsonb_array_length(coalesce(r.details -> 'criticalAcknowledgements', '[]'::jsonb)) = 0
       and not exists (
         select 1 from public.notifications n
          where n.source_table = 'lab_results'
            and n.source_id in (select id from public.lab_results where action_id = r.id)
            and n.acknowledged_at is not null
       ) then
      v_sent := v_sent + public.notify_users(
        p_recipients    => public.lab_critical_recipients(r.id),
        p_category      => 'lab_critical',
        p_severity      => 'critical',
        p_title         => 'Still unanswered - critical result: ' || coalesce(r.patient_name, 'a patient')
                           || ' - ' || r.title,
        p_body          => 'Nobody has said what is being done about this critical result.',
        p_dedupe_suffix => r.first_id::text || ':' || v_bucket,
        p_patient_id    => r.patient_id,
        p_encounter_id  => r.encounter_id,
        p_source_table  => 'lab_results',
        p_source_id     => r.first_id,
        p_action_route  => '/encounters/' || r.encounter_id::text || '/orders'
      );
    end if;
  end loop;
  return v_sent;
end;
$$;

revoke execute on function public.sweep_critical_lab_results(interval) from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('lab-critical-sweep')
      where exists (select 1 from cron.job where jobname = 'lab-critical-sweep');
    perform cron.schedule('lab-critical-sweep', '*/5 * * * *',
                          $cron$select public.sweep_critical_lab_results();$cron$);
  else
    raise notice 'pg_cron is not installed; sweep_critical_lab_results() is installed but not scheduled.';
  end if;
end;
$$;
