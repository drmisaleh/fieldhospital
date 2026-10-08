-- A cancelled visit can be restored again, with what was ordered for it;
-- and a visit is moved only from the state the screen showed.
--
-- 1. Restore. 20261222200001 keeps a closed visit as it closed: a signed-in
--    user changes nothing on a row whose discharge or cancellation is set.
--    set_opd_visit_state('restore') and restore_encounter_opened_in_error
--    run as the user (security invoker) and clear cancelled_at - so every
--    restore of a cancelled outpatient booking, a "Left unseen" visit, a
--    closed missed visit, or an encounter opened in error was refused with
--    "This visit is closed and is kept as it closed". The two now name the
--    row in app.restoring_visit, as the database's other functions name
--    the row they are allowed to write (app.reviewing_result,
--    app.executing_disposition_order), and the guard lets that one row
--    through. A client cannot set it: it is not a function the API serves.
--
-- 2. What was ordered for the visit comes back with it. Cancelling a
--    booking cancels the orders held for its arrival (20261127100000), and
--    a cancelled lab or imaging order is never un-cancelled ("place a new
--    one"). Restoring the booking left the doctor's next-visit tests gone,
--    silently. Orders cancelled with the visit are now marked so
--    (details.cancelledWithVisit), and restoring the visit puts them back
--    on hold - only those, and only for that visit. Orders cancelled with a
--    visit before this migration are known by their reason.
--
-- 3. A stale tap is refused. The board sends only where a visit should go,
--    and several states may go there: "Left unseen" on a card still showing
--    Waiting cancelled a patient a doctor had just called in on another
--    device, and "Back to waiting" on a Ready card cleared a consultation
--    under way. set_opd_visit_state takes p_expected, the state the screen
--    showed, and refuses when the visit has moved since. Null keeps the old
--    behaviour for callers that have not looked (the database's own).

-- How a state reads in a sentence.
create or replace function public.opd_visit_state_words(p_state text)
returns text
language sql
immutable
set search_path = public
as $$
  select case p_state
    when 'booked'         then 'booked'
    when 'waiting'        then 'waiting'
    when 'ready'          then 'ready in a room'
    when 'inConsultation' then 'in consultation'
    when 'done'           then 'signed off'
    when 'noShow'         then 'a no-show'
    when 'cancelled'      then 'cancelled'
    else coalesce(p_state, 'unknown')
  end;
$$;

-- ---------------------------------------------------------------------------
-- 1. The closed-visit guard lets the restored row through.
-- ---------------------------------------------------------------------------
create or replace function public.guard_closed_encounter_row()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is null or current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if old.discharge_date_time is null and old.cancelled_at is null then
    return new;
  end if;
  -- Added (20261223200000): the visit a restore names, and only it.
  if coalesce(current_setting('app.restoring_visit', true), '') = old.id::text then
    return new;
  end if;
  -- active_until is kept by its own trigger from the other columns.
  if (to_jsonb(new) - 'active_until') is distinct from (to_jsonb(old) - 'active_until') then
    raise exception 'This visit is closed and is kept as it closed.'
      using hint = 'encounter_closed',
            detail = 'Revert the discharge, with a reason, to change it.';
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Orders cancelled with a visit come back with it.
-- ---------------------------------------------------------------------------

-- Whether an order's details say it was cancelled with its visit: marked so
-- from 20261223200000, known by its reason before.
create or replace function public.cancelled_with_visit(p_details jsonb)
returns boolean
language sql
immutable
set search_path = public
as $$
  select coalesce(p_details ->> 'releaseOn', '') = 'arrival'
     and (coalesce(p_details ->> 'cancelledWithVisit', '') = 'true'
          or coalesce(p_details ->> 'discontinueReason', '') like 'Visit cancelled: %');
$$;

create or replace function public.guard_cancelled_order()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if lower(old.status) = 'cancelled'
     and old.category::text in ('laboratory', 'radiology', 'procedure', 'consultation')
     and lower(new.status) is distinct from 'cancelled' then
    -- Added (20261223200000): an order held for a visit's arrival, cancelled
    -- with the visit, goes back on hold when that visit is restored.
    if coalesce(current_setting('app.restoring_visit', true), '') = new.encounter_id::text
       and lower(new.status) = 'held'
       and public.cancelled_with_visit(old.details) then
      return new;
    end if;
    raise exception 'This order was cancelled; place a new one.' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create or replace function public.cancel_orders_held_for_arrival(p_encounter_id uuid, p_reason text)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc   public.encounters;
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in to cancel a visit.' using errcode = '42501';
  end if;
  select * into v_enc from public.encounters where id = p_encounter_id;
  -- Only with the visit: never on one still going ahead.
  if not found or v_enc.cancelled_at is null then
    return 0;
  end if;
  update public.actions
     set status  = 'cancelled',
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'discontinueReason',  'Visit cancelled: ' || coalesce(nullif(trim(p_reason), ''), 'no reason given'),
           'discontinuedAt',     date_trunc('milliseconds', now()),
           'discontinuedById',   auth.uid(),
           -- Added (20261223200000): restoring the visit brings it back.
           'cancelledWithVisit', true
         )
   where encounter_id = p_encounter_id
     and lower(status) = 'held'
     and details ->> 'releaseOn' = 'arrival';
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

create or replace function public.restore_orders_cancelled_with_visit(p_encounter_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc   public.encounters;
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in to restore a visit.' using errcode = '42501';
  end if;
  -- Only inside a restore of this very visit, which has run its checks.
  if coalesce(current_setting('app.restoring_visit', true), '') <> p_encounter_id::text then
    raise exception 'Orders come back only with the visit they were cancelled with.'
      using errcode = '42501';
  end if;
  select * into v_enc from public.encounters where id = p_encounter_id;
  if not found or v_enc.cancelled_at is not null then
    return 0;
  end if;
  -- Null rather than removed: keep_order_details puts back a key an update
  -- leaves out.
  update public.actions
     set status  = 'held',
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'discontinueReason',  null,
           'discontinuedAt',     null,
           'discontinuedById',   null,
           'cancelledWithVisit', null
         )
   where encounter_id = p_encounter_id
     and lower(status) = 'cancelled'
     and public.cancelled_with_visit(details);
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

comment on function public.restore_orders_cancelled_with_visit(uuid) is
  'Puts back on hold the orders cancelled with an outpatient visit, as the visit is restored. Called by set_opd_visit_state.';

revoke execute on function public.restore_orders_cancelled_with_visit(uuid) from public, anon;
grant execute on function public.restore_orders_cancelled_with_visit(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. set_opd_visit_state: as 20261127100000, with p_expected, and a restore
--    the guard lets through.
-- ---------------------------------------------------------------------------
drop function if exists public.set_opd_visit_state(uuid, text, text, text);

create or replace function public.set_opd_visit_state(
  p_encounter_id uuid,
  p_state        text,
  p_reason       text default null,
  p_room         text default null,
  p_expected     text default null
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

  -- Added (20261223200000): moved since the screen was drawn.
  if nullif(trim(p_expected), '') is not null and trim(p_expected) <> v_from then
    raise exception 'This visit is now %, not %: someone changed it. Look again before changing it.',
      public.opd_visit_state_words(v_from), public.opd_visit_state_words(trim(p_expected))
      using errcode = '40001', hint = 'opd_state_changed';
  end if;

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
    -- What was ordered for this visit starts now.
    perform public.release_orders_on_arrival(v_enc.id);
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

    -- A booking withdrawn, a missed one closed, a patient who left without
    -- being seen, or a visit opened in error: one in consultation is
    -- cancelled only while nothing clinical is on it.
    when 'cancelled' then
      if nullif(trim(p_reason), '') is null then
        raise exception 'Say why the visit is cancelled.'
          using errcode = '22023';
      end if;
      if v_from not in ('booked', 'noShow', 'waiting', 'ready', 'inConsultation') then
        raise exception 'A visit that is % cannot be cancelled.', v_from
          using errcode = '22023';
      end if;
      if v_from = 'inConsultation' and (
           exists (select 1 from public.actions a
                    where a.encounter_id = v_enc.id
                      and a.status not in ('cancelled', 'discontinued'))
           or exists (select 1 from public.clinical_entries e
                       where e.encounter_id = v_enc.id
                         and e.status = 'signed')
           or exists (select 1 from public.diagnoses d
                       where d.encounter_id = v_enc.id)) then
        raise exception 'This visit has orders, a signed note or a diagnosis on it; sign it off instead.'
          using errcode = '22023';
      end if;
      update public.encounters
         set cancelled_at  = v_now,
             cancel_reason = trim(p_reason),
             is_no_show    = false
       where id = v_enc.id;
      -- Orders held for this visit go with it.
      perform public.cancel_orders_held_for_arrival(v_enc.id, trim(p_reason));

    -- Undo a no-show or a cancellation: back to what it was before.
    when 'restore' then
      if v_from not in ('noShow', 'cancelled') then
        raise exception 'Only a no-show or a cancelled visit is restored; this one is %.', v_from
          using errcode = '22023';
      end if;
      -- Changed (20261223200000): named, so the closed-visit guard lets
      -- this row through; and its orders come back with it.
      perform set_config('app.restoring_visit', v_enc.id::text, true);
      update public.encounters
         set is_no_show    = false,
             cancelled_at  = null,
             cancel_reason = null
       where id = v_enc.id;
      if v_from = 'cancelled' then
        perform public.restore_orders_cancelled_with_visit(v_enc.id);
        -- A visit cancelled after arrival is back in the queue: anything
        -- still held for its arrival starts.
        perform public.release_orders_on_arrival(v_enc.id);
      end if;
      perform set_config('app.restoring_visit', '', true);

    else
      raise exception 'Unknown visit state %.', p_state
        using errcode = '22023';
  end case;

  select * into v_enc from public.encounters where id = p_encounter_id;
  return public.opd_visit_state(v_enc);
end;
$$;

comment on function public.set_opd_visit_state(uuid, text, text, text, text) is
  'Checks an outpatient visit in (waiting), rooms it (ready, with p_room), calls it in (inConsultation), '
  'marks a booking a noShow, cancels it with a reason, or restores a no-show or cancellation. '
  'With p_expected, refuses when the visit is no longer in that state. Returns the new state.';

revoke execute on function public.set_opd_visit_state(uuid, text, text, text, text) from public, anon;
grant execute on function public.set_opd_visit_state(uuid, text, text, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 1. restore_encounter_opened_in_error: as 20261211200000, its own restore
--    of an ER visit or an admission named for the guard too.
-- ---------------------------------------------------------------------------
create or replace function public.restore_encounter_opened_in_error(p_encounter_id uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_enc public.encounters%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Restoring an encounter requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('edit_encounter') then
    raise exception 'Restoring an encounter requires the edit_encounter permission.'
      using errcode = '42501';
  end if;

  select * into v_enc from public.encounters
   where id = p_encounter_id
     for update;
  if not found then
    raise exception 'Encounter % was not found.', p_encounter_id
      using errcode = 'P0002';
  end if;

  if v_enc.type = 'opd' then
    perform public.set_opd_visit_state(p_encounter_id, 'restore');
    return;
  end if;

  if v_enc.cancelled_at is null then
    raise exception 'This encounter is not marked opened in error.'
      using errcode = '22023';
  end if;

  -- Added (20261223200000): named, so the closed-visit guard lets it through.
  perform set_config('app.restoring_visit', p_encounter_id::text, true);
  update public.encounters
     set cancelled_at  = null,
         cancel_reason = null
   where id = p_encounter_id;
  perform set_config('app.restoring_visit', '', true);
end;
$$;
