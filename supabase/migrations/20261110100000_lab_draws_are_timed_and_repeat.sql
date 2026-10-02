-- Migration: 20261110100000_lab_draws_are_timed_and_repeat.sql
-- Description: A lab order may be timed - the 06:00 bloods ordered on the
-- evening round - and may repeat as a series of timed orders, "FBC daily
-- at 06:00 x 3", each its own draw, specimen and result.
--
-- The draw time is details.drawAt on an ordinary lab order, which stays
-- 'requested' (Not drawn): advance_lab_specimen, the worklists and the
-- result path need nothing new. Scheduled is when that time is still ahead
-- - the app reads it so, and keeps such orders off the bench and out of
-- Pending. A series is one order per draw sharing details.seriesId, with
-- seriesIndex / seriesCount / seriesEveryHours.
--
--   1. lab_draw_at(): the draw time, indexable.
--   2. hospital_settings: the ward round times "Morning round" and "Evening
--      round" mean, 06:00 and 18:00 until an admin with configure_facility
--      sets them (set_lab_round_times).
--   3. guard_lab_series: a series runs a week and fourteen draws at most,
--      then is renewed - checked on the server, not only in the form.
--   4. The laboratory hears of a timed draw when it comes due, not when it
--      is ordered (notify_on_action_lifecycle, sweep_lab_draws every 5 min).
--   5. stop_lab_series: the draws of a series not yet taken are cancelled,
--      with a reason, for whoever may place orders.
--   6. A discharge cancels the encounter's draws timed for after it.
--   7. A plan closed as completed does not wait on its future draws.
--
-- No column is added to actions.

-- ---------------------------------------------------------------------------
-- 1. The draw time, indexable.
-- ---------------------------------------------------------------------------
-- The app writes drawAt as UTC ISO-8601 with a Z, so the cast does not
-- depend on the session time zone. A malformed value is no time.
create or replace function public.lab_draw_at(p_details jsonb)
returns timestamptz
language plpgsql
immutable
set search_path = public
as $$
begin
  return nullif(btrim(p_details ->> 'drawAt'), '')::timestamptz;
exception when others then
  return null;
end;
$$;

comment on function public.lab_draw_at(jsonb) is
  'A lab order''s details.drawAt as a timestamptz, or null (draw now).';

create index if not exists actions_lab_draw_at_idx
  on public.actions (public.lab_draw_at(details))
  where category = 'laboratory';

create index if not exists actions_lab_series_idx
  on public.actions ((details ->> 'seriesId'))
  where category = 'laboratory' and details ? 'seriesId';

-- ---------------------------------------------------------------------------
-- 2. The hospital's round times.
-- ---------------------------------------------------------------------------
create table if not exists public.hospital_settings (
  id            boolean primary key default true check (id),
  morning_round time not null default '06:00',
  evening_round time not null default '18:00',
  updated_at    timestamptz not null default now(),
  updated_by    uuid references public.profiles (id)
);

comment on table public.hospital_settings is
  'One row of hospital-wide settings: the ward round times lab draws are '
  'timed to. Changed through set_lab_round_times.';

insert into public.hospital_settings (id) values (true) on conflict (id) do nothing;

alter table public.hospital_settings enable row level security;

drop policy if exists hospital_settings_select on public.hospital_settings;
create policy hospital_settings_select on public.hospital_settings
  for select to authenticated using (true);

grant select on public.hospital_settings to authenticated;

create or replace function public.set_lab_round_times(p_morning time, p_evening time)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in to change the round times.' using errcode = '42501';
  end if;
  if not public.has_permission('configure_facility') then
    raise exception 'Changing the round times is for whoever configures the facility.'
      using errcode = '42501';
  end if;
  if p_morning is null or p_evening is null then
    raise exception 'Both round times are needed.' using errcode = '22023';
  end if;
  update public.hospital_settings
     set morning_round = p_morning,
         evening_round = p_evening,
         updated_at    = now(),
         updated_by    = auth.uid()
   where id;
end;
$$;

comment on function public.set_lab_round_times(time, time) is
  'Sets the ward round times lab draws are timed to (configure_facility).';

revoke execute on function public.set_lab_round_times(time, time) from public, anon;
grant execute on function public.set_lab_round_times(time, time) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. A series runs a week and fourteen draws at most.
-- ---------------------------------------------------------------------------
create or replace function public.guard_lab_series()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_count int;
  v_index int;
  v_every int;
  v_at    timestamptz;
begin
  if new.category <> 'laboratory' then
    return new;
  end if;

  v_at := public.lab_draw_at(new.details);
  if tg_op = 'INSERT' and v_at is not null and v_at > now() + interval '8 days' then
    raise exception 'A lab draw is timed within a week; renew it nearer the time.'
      using errcode = '22023';
  end if;

  if not (new.details ? 'seriesId') then
    return new;
  end if;
  begin
    v_count := (new.details ->> 'seriesCount')::int;
    v_index := (new.details ->> 'seriesIndex')::int;
    v_every := (new.details ->> 'seriesEveryHours')::int;
  exception when others then
    raise exception 'A lab series needs its draw number, count and interval.'
      using errcode = '22023';
  end;
  if v_count is null or v_index is null or v_every is null
     or v_count < 2 or v_count > 14
     or v_index < 1 or v_index > v_count
     or v_every < 1
     or v_count * v_every > 7 * 24 then
    raise exception 'A lab series runs a week and fourteen draws at most, then is renewed.'
      using errcode = '22023';
  end if;
  return new;
end;
$$;

revoke execute on function public.guard_lab_series() from public, anon;

drop trigger if exists actions_guard_lab_series on public.actions;
create trigger actions_guard_lab_series
  before insert or update of details on public.actions
  for each row execute function public.guard_lab_series();

-- ---------------------------------------------------------------------------
-- 4. The laboratory hears of a timed draw when it comes due.
--
-- notify_on_action_lifecycle: unchanged from 20260922100000 except where
-- marked.
-- ---------------------------------------------------------------------------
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
  v_spec     text;
begin
  if new.category not in ('laboratory', 'radiology', 'consultation') then
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;
  v_patient := coalesce(v_patient, 'a patient');

  v_severity := case
    when new.priority in ('stat', 'emergency', 'urgent') then 'warning'
    else 'info'
  end;

  -- -------------------------------------------------------------------------
  -- Consultation: only the two disciplines that have a caseload to queue into.
  -- Every other consult specialty is a conversation between clinicians and has
  -- never generated an inbox entry; widening that here would spam the whole
  -- medical staff on the day this deploys.
  -- -------------------------------------------------------------------------
  if new.category = 'consultation' then
    if tg_op <> 'INSERT' then
      return new;
    end if;

    v_spec := lower(coalesce(new.details->>'specialty', ''));

    if v_spec = 'physiotherapy' then
      v_label := 'Physiotherapy';
      v_perm  := 'record_physio_session';
    elsif v_spec = 'mhpss' then
      v_label := 'MHPSS';
      v_perm  := 'record_mhpss_session';
    else
      return new;
    end if;

    perform public.notify_users(
      p_recipients    => public.users_with_permission(v_perm),
      p_category      => 'therapy_referral',
      p_severity      => v_severity,
      p_title         => v_label || ' referral: ' || v_patient,
      p_body          => coalesce(new.description, new.title)
                         || ' - ' || new.priority::text || ' priority.',
      p_dedupe_suffix => new.id::text,
      p_patient_id    => new.patient_id,
      p_encounter_id  => new.encounter_id,
      p_source_table  => 'actions',
      p_source_id     => new.id,
      p_action_route  => '/encounters/' || new.encounter_id::text
    );
    return new;
  end if;

  if new.category = 'laboratory' then
    v_label := 'Lab';
    v_perm  := 'enter_lab_results';
  else
    v_label := 'Imaging';
    v_perm  := 'upload_imaging';
  end if;

  -- A. Order placed -> whoever fulfils that department's work.
  if tg_op = 'INSERT' then
    -- Changed (20261110100000): a lab draw timed for later - the 06:00
    -- bloods ordered at 22:00 - is not the laboratory's yet. sweep_lab_draws
    -- tells them when it comes due, under the same dedupe key.
    if new.category = 'laboratory'
       and public.lab_draw_at(new.details) > now() + interval '30 minutes' then
      return new;
    end if;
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

-- Each timed draw coming due in the next half hour, as the order itself
-- would have told the laboratory - the same category and dedupe key, so a
-- draw is announced once whichever path reaches it. p_lookback keeps a first
-- run from announcing a week of draws already taken.
create or replace function public.sweep_lab_draws(p_lookback interval default '12 hours')
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sent    integer := 0;
  v_lab     uuid[] := public.users_with_permission('enter_lab_results');
  r         record;
begin
  for r in
    select a.id, a.patient_id, a.encounter_id, a.title, a.priority,
           public.lab_draw_at(a.details) as draw_at,
           p.name as patient_name
      from public.actions a
      left join public.patients p on p.id = a.patient_id
     where a.category = 'laboratory'
       and lower(a.status) = 'requested'
       and public.lab_draw_at(a.details) <= now() + interval '30 minutes'
       and public.lab_draw_at(a.details) > now() - p_lookback
  loop
    v_sent := v_sent + public.notify_users(
      p_recipients    => v_lab,
      p_category      => 'lab_order',
      p_severity      => case when r.priority::text in ('stat', 'emergency') then 'warning' else 'info' end,
      p_title         => 'Lab request: ' || r.title,
      p_body          => 'For ' || coalesce(r.patient_name, 'a patient') || ' - draw at '
                         || to_char(r.draw_at at time zone 'UTC', 'HH24:MI') || ' UTC.',
      p_dedupe_suffix => r.id::text,
      p_patient_id    => r.patient_id,
      p_encounter_id  => r.encounter_id,
      p_source_table  => 'actions',
      p_source_id     => r.id,
      p_action_route  => '/lab-portal'
    );
  end loop;
  return v_sent;
end;
$$;

comment on function public.sweep_lab_draws(interval) is
  'Tells the laboratory of timed lab draws coming due. Every 5 minutes under pg_cron.';

revoke execute on function public.sweep_lab_draws(interval) from public, anon, authenticated;
grant execute on function public.sweep_lab_draws(interval) to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('lab-draws-sweep')
      where exists (select 1 from cron.job where jobname = 'lab-draws-sweep');
    perform cron.schedule('lab-draws-sweep', '*/5 * * * *',
                          $cron$select public.sweep_lab_draws();$cron$);
  else
    raise notice 'pg_cron is not installed; sweep_lab_draws() is installed but not scheduled.';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Stopping a series.
-- ---------------------------------------------------------------------------
create or replace function public.stop_lab_series(p_series_id text, p_reason text)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_reason text := nullif(btrim(p_reason), '');
  v_name   text;
  v_n      integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in to stop a lab series.' using errcode = '42501';
  end if;
  if not public.has_permission('create_clinical_plan') then
    raise exception 'Stopping a lab series is for whoever may place orders.'
      using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'A lab series is stopped with a reason.' using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.status_reason', v_reason, true);
  update public.actions
     set status  = 'cancelled',
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'cancelReason', v_reason,
           'cancelledAt', date_trunc('milliseconds', now()),
           'cancelledBy', coalesce(v_name, 'Staff'),
           'cancelledById', auth.uid())
   where category = 'laboratory'
     and details ->> 'seriesId' = p_series_id
     and lower(status) in ('requested', 'held');
  get diagnostics v_n = row_count;
  perform set_config('app.status_reason', '', true);

  if v_n = 0 then
    raise exception 'No draw of that series is left to stop.' using errcode = 'P0001';
  end if;
  return v_n;
end;
$$;

comment on function public.stop_lab_series(text, text) is
  'Cancels the draws of a lab series not yet taken, with a reason.';

revoke execute on function public.stop_lab_series(text, text) from public, anon;
grant execute on function public.stop_lab_series(text, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 7. A completed plan does not wait on its future draws.
--
-- Unchanged from 20261109100000 except where marked.
-- ---------------------------------------------------------------------------
create or replace function public.plan_open_orders(p_plan_id uuid, p_closing_as text)
returns text[]
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(array_agg(title order by title), '{}')
    from (
      select a.title from public.actions a
       where a.plan_id = p_plan_id and public.action_is_open(a)
         -- Added: a follow-up outlives a plan that is finished; it stays on
         -- the patient until it is done or cancelled itself.
         and not (a.category::text = 'followUp' and p_closing_as = 'completed')
         -- Added (20261110100000): so does a lab draw timed for later - the
         -- rest of a series, tomorrow's 06:00 bloods.
         and not (a.category::text = 'laboratory' and p_closing_as = 'completed'
                  and lower(a.status) = 'requested'
                  and public.lab_draw_at(a.details) > now())
      union all
      select m.medication_name from public.medication_orders m
       where m.plan_id = p_plan_id
         and lower(m.status::text) not in ('completed', 'discontinued', 'cancelled')
    ) open_orders
$$;

-- ---------------------------------------------------------------------------
-- 6. A discharge cancels the encounter's draws timed for after it.
--
-- execute_encounter_discharge: unchanged from 20261109100000 except where
-- marked.
-- ---------------------------------------------------------------------------
create or replace function public.execute_encounter_discharge(
  p_encounter_id           uuid,
  p_disposition            public.encounter_disposition,
  p_disposition_order_id   uuid        default null,
  p_discharged_at          timestamptz default null,
  p_discharge_summary      text        default null,
  p_execution              jsonb       default null,
  p_is_daycare             boolean     default false,
  p_is_immediate           boolean     default true,
  p_scheduled_admission_at timestamptz default null,
  p_ward                   text        default null,
  p_bed_number             text        default null,
  p_transfer_reason        text        default null,
  p_clinic_id              uuid        default null,
  p_clinic_name            text        default null,
  p_opd_follow_up_at       timestamptz default null,
  p_opd_reason             text        default null,
  p_receiving_facility     text        default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now        timestamptz := now();
  v_uid        text := auth.uid()::text;
  v_author     text;
  v_role       text;
  v_enc        public.encounters%rowtype;
  v_order      public.actions%rowtype;
  v_ordered    text;
  v_kind       text;
  v_follow     public.encounters%rowtype;
  v_has_follow boolean := false;
  v_matches    boolean := false;
  v_follow_id  uuid;
  v_ward       text := nullif(trim(p_ward), '');
  v_bed        text := nullif(trim(p_bed_number), '');
begin
  if auth.uid() is null then
    raise exception 'Recording a discharge requires a signed-in user.'
      using errcode = '42501';
  end if;

  -- Changed: there is no discharge without a disposition order.
  if p_disposition_order_id is null then
    raise exception
      'A discharge carries out a disposition order. Order the disposition first, then carry it out.'
      using errcode = '22023';
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Encounter % was not found.', p_encounter_id
      using errcode = 'P0002';
  end if;

  select name, role::text into v_author, v_role
    from public.profiles where id = auth.uid();
  v_author := coalesce(v_author, 'Staff');
  v_role   := coalesce(v_role, 'Provider');

  -- 1. Authority, and the order.
  if not (public.has_permission('close_encounter')
          or public.has_permission('create_clinical_plan')
          or public.has_permission('nursing_care_plans')) then
    raise exception 'You do not have permission to execute disposition orders.'
      using errcode = '42501';
  end if;

  select * into v_order from public.actions
   where id = p_disposition_order_id
     for update;
  if not found then
    raise exception 'Disposition order % was not found.', p_disposition_order_id
      using errcode = 'P0002';
  end if;
  if v_order.category <> 'disposition' then
    raise exception 'Order % is a % order, not a disposition order.',
      v_order.id, v_order.category
      using errcode = '22023';
  end if;
  if v_order.encounter_id <> v_enc.id then
    raise exception 'Disposition order % belongs to another encounter.', v_order.id
      using errcode = '22023';
  end if;
  if v_order.status in ('executed', 'completed', 'cancelled', 'discontinued') then
    raise exception 'This disposition order is already %.', v_order.status
      using errcode = '22023';
  end if;

  v_ordered := public.ordered_disposition(v_order.details);

  -- A nurse carries the order out as written. Sending the patient somewhere
  -- else is a clinical decision, so it takes the authority to discharge.
  if p_disposition::text <> v_ordered
     and not public.has_permission('close_encounter') then
    raise exception
      'This order is for %; carrying out a different disposition requires the close_encounter permission.',
      v_ordered
      using errcode = '42501';
  end if;

  perform set_config('app.executing_disposition_order', v_order.id::text, true);
  update public.actions
     set status     = 'executed',
         details    = coalesce(details, '{}'::jsonb)
                      || jsonb_build_object(
                           'executedById', v_uid,
                           'executedAt',   v_now)
                      || case
                           when p_execution is null
                             or jsonb_typeof(p_execution) <> 'object'
                             then '{}'::jsonb
                           else jsonb_build_object('execution', jsonb_strip_nulls(p_execution))
                         end,
         updated_at = v_now
   where id = v_order.id;
  perform set_config('app.executing_disposition_order', '', true);

  -- 2. An internal transfer moves the patient and leaves the encounter open.
  if p_disposition = 'internalTransfer' then
    update public.encounters
       set ward_number = coalesce(v_ward, ward_number),
           bed_number  = coalesce(v_bed, bed_number)
     where id = v_enc.id;

    insert into public.clinical_entries
      (encounter_id, patient_id, type, author_id, author_name, author_role, created_at, payload)
    values (
      v_enc.id, v_enc.patient_id, 'genericNote', v_uid, v_author, v_role, v_now,
      jsonb_build_object(
        'title',    'Internal Transfer Handover',
        'content',  'Internal Transfer to: ' || coalesce(v_ward, 'Unit')
                    || coalesce(' (Bed ' || v_bed || ')', '')
                    || coalesce(E'\nReason: ' || nullif(trim(p_transfer_reason), ''), ''),
        'category', 'Transfer Handover'
      )
    );
    return null;
  end if;

  -- Added (20261109100000): what happens to each follow-up this encounter
  -- ordered that is still open - kept on the patient, done, or cancelled.
  -- None is left undecided.
  perform public.apply_follow_up_decisions(
    v_enc.id,
    case when jsonb_typeof(p_execution -> 'followUpDecisions') = 'array'
         then p_execution -> 'followUpDecisions'
         else '[]'::jsonb end
  );

  -- Added (20261110100000): a lab draw timed for after the patient has
  -- left - the rest of a series, tomorrow's 06:00 bloods - is cancelled
  -- with them. Nobody wants it, so nobody is asked.
  perform set_config('app.status_reason', 'Patient discharged', true);
  update public.actions
     set status  = 'cancelled',
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'cancelReason', 'Patient discharged',
           'cancelledAt', date_trunc('milliseconds', v_now),
           'cancelledBy', v_author,
           'cancelledById', auth.uid())
   where encounter_id = v_enc.id
     and category = 'laboratory'
     and lower(status) in ('requested', 'held')
     and public.lab_draw_at(details) > v_now;
  perform set_config('app.status_reason', '', true);

  -- 3. The follow-up this disposition leaves behind, reconciled with any an
  --    earlier discharge made (a revert removes it, so this is rare now).
  v_kind := case
    when p_disposition = 'scheduleOpd' then 'opd'
    when p_disposition = 'inpatientAdmission' and coalesce(p_is_immediate, true)
      then 'admission'
    when p_disposition = 'inpatientAdmission' then 'scheduledAdmission'
  end;

  if v_enc.follow_up_encounter_id is not null then
    select * into v_follow from public.encounters
     where id = v_enc.follow_up_encounter_id
       for update;
    v_has_follow := found;
  end if;
  if not v_has_follow then
    select * into v_follow from public.encounters
     where parent_encounter_id = v_enc.id
     order by "timestamp" desc
     limit 1
       for update;
    v_has_follow := found;
  end if;

  v_matches := v_has_follow and case v_kind
    when 'opd' then v_follow.type = 'opd'
    when 'admission' then
      v_follow.type = 'admission' and not v_follow.is_admission_scheduled
    when 'scheduledAdmission' then
      v_follow.type = 'admission' and v_follow.is_admission_scheduled
    else false
  end;

  if v_has_follow and not v_matches then
    if not public.has_permission('delete_records') then
      raise exception
        'The earlier % follow-up no longer fits this disposition, and removing it requires the delete_records permission. Cancel it from its own chart, then save again.',
        v_follow.type
        using errcode = '42501';
    end if;
    -- follow_up_encounter_id references it with no ON DELETE rule.
    update public.encounters set follow_up_encounter_id = null where id = v_enc.id;
    begin
      delete from public.encounters where id = v_follow.id;
    exception when foreign_key_violation then
      raise exception
        'The earlier % follow-up already has clinical records, so it cannot be replaced. Cancel it from its own chart, then save again.',
        v_follow.type
        using errcode = '23503';
    end;
  end if;

  if v_matches then
    v_follow_id := v_follow.id;
    if v_kind = 'opd' then
      update public.encounters
         set admission_date_time = coalesce(p_opd_follow_up_at, admission_date_time),
             clinic_id           = coalesce(p_clinic_id, clinic_id),
             clinic_name         = coalesce(nullif(trim(p_clinic_name), ''), clinic_name)
       where id = v_follow.id;
    elsif v_kind = 'scheduledAdmission' then
      update public.encounters
         set is_daycare          = coalesce(p_is_daycare, false),
             admission_date_time = coalesce(p_scheduled_admission_at, admission_date_time),
             ward_number         = coalesce(v_ward, ward_number)
       where id = v_follow.id;
    else
      update public.encounters
         set is_daycare  = coalesce(p_is_daycare, false),
             ward_number = coalesce(v_ward, ward_number),
             bed_number  = coalesce(v_bed, bed_number)
       where id = v_follow.id;
    end if;
  elsif v_kind = 'opd' then
    insert into public.encounters
      (patient_id, type, "timestamp", created_by, icrc_id, admission_date_time,
       parent_encounter_id, is_admission_scheduled, clinic_id, clinic_name)
    values (
      v_enc.patient_id, 'opd', v_now, v_uid, v_enc.icrc_id,
      coalesce(p_opd_follow_up_at, v_now + interval '3 days'),
      v_enc.id, true, p_clinic_id, nullif(trim(p_clinic_name), '')
    )
    returning id into v_follow_id;

    if nullif(trim(p_opd_reason), '') is not null then
      insert into public.clinical_entries
        (encounter_id, patient_id, type, author_id, author_name, author_role, created_at, payload)
      values (
        v_follow_id, v_enc.patient_id, 'initialAssessment', v_uid, v_author, v_role, v_now,
        jsonb_build_object(
          'chiefComplaint',     trim(p_opd_reason),
          'hpi',                '',
          'pastMedicalHistory', '',
          'physicalExam',       jsonb_build_object('generalAppearance', '')
        )
      );
    end if;
  elsif v_kind is not null then
    insert into public.encounters
      (patient_id, type, is_daycare, "timestamp", created_by, icrc_id,
       admission_date_time, ward_number, bed_number, parent_encounter_id,
       is_admission_scheduled)
    values (
      v_enc.patient_id, 'admission', coalesce(p_is_daycare, false), v_now, v_uid,
      v_enc.icrc_id,
      case when v_kind = 'admission' then v_now
           else coalesce(p_scheduled_admission_at, v_now + interval '7 days') end,
      v_ward,
      case when v_kind = 'admission' then v_bed end,
      v_enc.id,
      v_kind = 'scheduledAdmission'
    )
    returning id into v_follow_id;
  end if;

  -- 4. The discharge summary.
  if nullif(trim(p_discharge_summary), '') is not null then
    insert into public.clinical_entries
      (encounter_id, patient_id, type, author_id, author_name, author_role, created_at, payload)
    values (
      v_enc.id, v_enc.patient_id, 'genericNote', v_uid, v_author, v_role, v_now,
      jsonb_build_object(
        'title',    'Discharge Summary',
        'content',  trim(p_discharge_summary),
        'category', 'Discharge Summary'
      )
    );
  end if;

  -- 5. The discharge, admitted by the encounter guard through
  --    app.discharge_order_encounter - the only way one is recorded.
  perform set_config('app.discharge_order_encounter', v_enc.id::text, true);
  update public.encounters
     set discharge_date_time    = coalesce(p_discharged_at, discharge_date_time, v_now),
         disposition            = p_disposition,
         discharged_by_id       = v_uid,
         referred_hospital_name = case
           when p_disposition = 'referToHospital'
             then coalesce(
               nullif(trim(p_receiving_facility), ''),
               nullif(trim(v_order.details ->> 'receivingFacility'), ''))
         end,
         follow_up_encounter_id = v_follow_id
   where id = v_enc.id;
  perform set_config('app.discharge_order_encounter', '', true);

  return v_follow_id;
end;
$$;
