-- An outpatient is roomed before the doctor sees them, and a booking nobody
-- kept is marked missed.
--
-- 1. Rooming. Between "waiting" and "in consultation" a visit can now be
--    "ready": the nurse has taken the vitals and the complaint, put the
--    patient in a room, and the doctor can take them. ready_at is when, and
--    opd_room is where (free text: clinics name their rooms as they like).
--    Sending a visit back from consultation leaves it ready, since the
--    patient is still roomed; sending a ready one back to waiting clears
--    the room.
--
--    Starting the consultation is not limited to those who write plans:
--    nurse-led clinics (dressings, injections) start their own.
--
-- 2. Missed bookings. A booked visit used to stay "booked" for ever when the
--    patient never came. sweep_missed_opd_visits marks one a no-show once
--    its booked time is p_grace past (default 12 hours: after the clinic's
--    day without needing to know the hospital's time zone), every hour
--    under pg_cron. no_show_at records when a visit was marked missed, by
--    hand or by the sweep; a restored visit keeps it, so the sweep does not
--    mark the same booking twice. The OPD portal lists missed visits that
--    have not been rebooked.

-- ---------------------------------------------------------------------------
-- 1. Columns.
-- ---------------------------------------------------------------------------
alter table public.encounters
  add column if not exists ready_at   timestamptz,
  add column if not exists opd_room   text,
  add column if not exists no_show_at timestamptz;

comment on column public.encounters.ready_at is
  'OPD: when the patient was roomed and ready for the clinician. Null while waiting.';
comment on column public.encounters.opd_room is
  'OPD: the room the patient waits in once ready.';
comment on column public.encounters.no_show_at is
  'OPD: when the booking was marked missed, by hand or by sweep_missed_opd_visits. Kept when restored.';

update public.encounters
   set no_show_at = "timestamp"
 where type = 'opd' and is_no_show and no_show_at is null;

-- ---------------------------------------------------------------------------
-- 2. The state, with "ready".
-- ---------------------------------------------------------------------------
create or replace function public.opd_visit_state(e public.encounters)
returns text
language sql
stable
set search_path = public
as $$
  select case
    when e.discharge_date_time is not null then 'done'
    when e.cancelled_at is not null        then 'cancelled'
    when e.is_no_show                      then 'noShow'
    when e.is_admission_scheduled          then 'booked'
    when e.consult_started_at is not null  then 'inConsultation'
    when e.ready_at is not null            then 'ready'
    else 'waiting'
  end
$$;

comment on function public.opd_visit_state(public.encounters) is
  'An outpatient visit''s state, read off its row: done, cancelled, noShow, booked, inConsultation, ready or waiting.';

-- ---------------------------------------------------------------------------
-- 3. Moving a visit, with "ready" and its room.
-- ---------------------------------------------------------------------------
drop function if exists public.set_opd_visit_state(uuid, text, text);

create or replace function public.set_opd_visit_state(
  p_encounter_id uuid,
  p_state        text,
  p_reason       text default null,
  p_room         text default null
)
returns text
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_enc  public.encounters%rowtype;
  v_from text;
  v_now  timestamptz := now();
  v_room text := nullif(trim(p_room), '');
begin
  if auth.uid() is null then
    raise exception 'Changing a visit requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('edit_encounter') then
    raise exception 'Changing a visit requires the edit_encounter permission.'
      using errcode = '42501';
  end if;

  select * into v_enc from public.encounters
   where id = p_encounter_id
     for update;
  if not found then
    raise exception 'Visit % was not found.', p_encounter_id
      using errcode = 'P0002';
  end if;
  if v_enc.type <> 'opd' then
    raise exception 'Only an outpatient visit is checked in, called or marked a no-show.'
      using errcode = '22023';
  end if;

  v_from := public.opd_visit_state(v_enc);
  if v_from = 'done' then
    raise exception 'This visit has been signed off; reopen it before changing it.'
      using errcode = '22023';
  end if;

  -- A booked patient at the desk is checked in by whichever step comes
  -- first: the booking is kept, and the arrival is now.
  if v_from in ('booked', 'noShow') and p_state in ('waiting', 'ready', 'inConsultation') then
    update public.encounters
       set is_admission_scheduled = false,
           is_no_show             = false,
           admission_date_time    = coalesce(admission_date_time, "timestamp"),
           "timestamp"            = v_now
     where id = v_enc.id;
  end if;

  case p_state
    -- Arrived; back to the queue from the room (the room is cleared); or
    -- back from the consultation (still roomed, so ready if it was).
    when 'waiting' then
      if v_from in ('booked', 'noShow') then
        null;
      elsif v_from = 'ready' then
        update public.encounters set ready_at = null, opd_room = null where id = v_enc.id;
      elsif v_from = 'inConsultation' then
        update public.encounters set consult_started_at = null where id = v_enc.id;
      else
        raise exception 'A visit that is % cannot be put in the queue.', v_from
          using errcode = '22023';
      end if;

    -- Roomed and ready for the clinician; or moved to another room.
    when 'ready' then
      if v_from in ('booked', 'noShow', 'waiting') then
        update public.encounters
           set ready_at = v_now, opd_room = v_room
         where id = v_enc.id;
      elsif v_from = 'ready' then
        update public.encounters set opd_room = v_room where id = v_enc.id;
      else
        raise exception 'A visit that is % cannot be marked ready.', v_from
          using errcode = '22023';
      end if;

    -- Called in.
    when 'inConsultation' then
      if v_from in ('booked', 'noShow', 'waiting', 'ready') then
        update public.encounters set consult_started_at = v_now where id = v_enc.id;
      else
        raise exception 'A visit that is % cannot be called in.', v_from
          using errcode = '22023';
      end if;

    when 'noShow' then
      if v_from <> 'booked' then
        raise exception 'Only a booked visit is a no-show; this one is %.', v_from
          using errcode = '22023';
      end if;
      update public.encounters
         set is_no_show = true, no_show_at = v_now
       where id = v_enc.id;

    -- A booking withdrawn, a missed one closed, or a patient who left
    -- without being seen.
    when 'cancelled' then
      if nullif(trim(p_reason), '') is null then
        raise exception 'Say why the visit is cancelled.'
          using errcode = '22023';
      end if;
      if v_from not in ('booked', 'noShow', 'waiting', 'ready') then
        raise exception 'A visit that is % cannot be cancelled.', v_from
          using errcode = '22023';
      end if;
      update public.encounters
         set cancelled_at  = v_now,
             cancel_reason = trim(p_reason),
             is_no_show    = false
       where id = v_enc.id;

    -- Undo a no-show or a cancellation: back to what it was before.
    when 'restore' then
      if v_from not in ('noShow', 'cancelled') then
        raise exception 'Only a no-show or a cancelled visit is restored; this one is %.', v_from
          using errcode = '22023';
      end if;
      update public.encounters
         set is_no_show    = false,
             cancelled_at  = null,
             cancel_reason = null
       where id = v_enc.id;

    else
      raise exception 'Unknown visit state %.', p_state
        using errcode = '22023';
  end case;

  select * into v_enc from public.encounters where id = p_encounter_id;
  return public.opd_visit_state(v_enc);
end;
$$;

comment on function public.set_opd_visit_state(uuid, text, text, text) is
  'Checks an outpatient visit in (waiting), rooms it (ready, with p_room), calls it in (inConsultation), '
  'marks a booking a noShow, cancels it with a reason, or restores a no-show or cancellation. '
  'Returns the new state.';

revoke execute on function public.set_opd_visit_state(uuid, text, text, text) from public, anon;
grant execute on function public.set_opd_visit_state(uuid, text, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Missed bookings.
-- ---------------------------------------------------------------------------
create or replace function public.sweep_missed_opd_visits(
  p_grace interval default '12 hours'
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
begin
  update public.encounters
     set is_no_show = true,
         no_show_at = now()
   where type = 'opd'
     and is_admission_scheduled
     and not coalesce(is_no_show, false)
     and no_show_at is null
     and cancelled_at is null
     and discharge_date_time is null
     and "timestamp" < now() - p_grace;
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

comment on function public.sweep_missed_opd_visits(interval) is
  'Marks an outpatient booking a no-show once its booked time is p_grace past. '
  'A booking restored after being marked is left alone. Hourly under pg_cron.';

revoke execute on function public.sweep_missed_opd_visits(interval) from public, anon, authenticated;
grant execute on function public.sweep_missed_opd_visits(interval) to service_role;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('opd-missed-visits-sweep')
      where exists (select 1 from cron.job where jobname = 'opd-missed-visits-sweep');
    perform cron.schedule('opd-missed-visits-sweep', '10 * * * *',
                          $cron$select public.sweep_missed_opd_visits();$cron$);
  else
    raise notice 'pg_cron is not installed; sweep_missed_opd_visits() is installed but not scheduled.';
  end if;
end;
$$;

-- To stop it without dropping anything:
--   select cron.unschedule('opd-missed-visits-sweep');
