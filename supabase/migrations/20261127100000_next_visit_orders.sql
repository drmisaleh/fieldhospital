-- What the doctor wants done at the next visit is ordered now, and starts
-- when the patient is checked in.
--
-- Epic's future orders: at sign-off the doctor orders the tests for the
-- return visit - the haemoglobin before the next dressing, the X-ray at
-- six weeks - and the front desk releases them on arrival, so the result
-- is there when the doctor sees the patient. Here they could only be
-- remembered, or written in the instructions.
--
-- 1. sign_off_opd_visit takes p_next_visit_orders: laboratory and imaging
--    orders, placed on the return visit it books, held (status 'held',
--    details.releaseStatus/holdUntil as every held order) with
--    details.releaseOn = 'arrival'. In the same transaction as the
--    sign-off. With no return visit booked they are refused.
-- 2. Checking that visit in (set_opd_visit_state, any arrival) releases
--    them: release_orders_on_arrival, as release_orders releases a held
--    order. Cancelling the booked visit cancels them with it.
-- 3. keep_order_details keeps releaseOn when an update leaves it out.

-- ---------------------------------------------------------------------------
-- 3. releaseOn is kept.
-- ---------------------------------------------------------------------------
create or replace function public.keep_order_details()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_key text;
begin
  foreach v_key in array array[
    'orderMode', 'readBack', 'enteredBy', 'enteredById',
    'cosignedAt', 'cosignedBy', 'cosignedById',
    'discontinueReason', 'discontinuedAt', 'discontinuedBy', 'discontinuedById',
    'replacesId', 'replacedById',
    'releaseStatus', 'holdUntil', 'releasedAt', 'releasedBy', 'releasedById',
    'dueFrom',
    'protocol',
    -- Added (20261127100000).
    'releaseOn'
  ] loop
    if coalesce(old.details, '{}'::jsonb) ? v_key
       and not coalesce(new.details, '{}'::jsonb) ? v_key then
      new.details := coalesce(new.details, '{}'::jsonb)
                     || jsonb_build_object(v_key, old.details -> v_key);
    end if;
  end loop;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Released on arrival; cancelled with the visit.
-- ---------------------------------------------------------------------------
create or replace function public.release_orders_on_arrival(p_encounter_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc   public.encounters;
  v_name  text;
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in to check a patient in.' using errcode = '42501';
  end if;
  select * into v_enc from public.encounters where id = p_encounter_id;
  -- Only once the patient is here: never on a visit still booked.
  if not found or v_enc.type <> 'opd'
     or public.opd_visit_state(v_enc) not in ('waiting', 'ready', 'inConsultation') then
    return 0;
  end if;
  select name into v_name from public.profiles where id = auth.uid();
  update public.actions
     set status  = coalesce(nullif(btrim(details ->> 'releaseStatus'), ''), 'requested'),
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'releasedAt',   date_trunc('milliseconds', now()),
           'releasedBy',   coalesce(v_name, 'Staff'),
           'releasedById', auth.uid()
         )
   where encounter_id = p_encounter_id
     and lower(status) = 'held'
     and details ->> 'releaseOn' = 'arrival';
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

comment on function public.release_orders_on_arrival(uuid) is
  'Starts the orders held for an outpatient visit''s arrival, once it has arrived. Called by set_opd_visit_state.';

revoke execute on function public.release_orders_on_arrival(uuid) from public, anon;
grant execute on function public.release_orders_on_arrival(uuid) to authenticated, service_role;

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
           'discontinueReason', 'Visit cancelled: ' || coalesce(nullif(trim(p_reason), ''), 'no reason given'),
           'discontinuedAt',    date_trunc('milliseconds', now()),
           'discontinuedById',  auth.uid()
         )
   where encounter_id = p_encounter_id
     and lower(status) = 'held'
     and details ->> 'releaseOn' = 'arrival';
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

comment on function public.cancel_orders_held_for_arrival(uuid, text) is
  'Cancels the orders held for a cancelled outpatient visit''s arrival. Called by set_opd_visit_state.';

revoke execute on function public.cancel_orders_held_for_arrival(uuid, text) from public, anon;
grant execute on function public.cancel_orders_held_for_arrival(uuid, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- set_opd_visit_state: as 20261124100000, releasing on arrival and
-- cancelling with the visit.
-- ---------------------------------------------------------------------------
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
    -- Added (20261127100000): what was ordered for this visit starts now.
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
    -- being seen, or (changed, 20261124100000) a visit opened in error: one
    -- in consultation is cancelled only while nothing clinical is on it.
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
      -- Added (20261127100000): orders held for this visit go with it.
      perform public.cancel_orders_held_for_arrival(v_enc.id, trim(p_reason));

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
-- 1. sign_off_opd_visit: as 20261122100000, with the next visit's orders.
-- ---------------------------------------------------------------------------
drop function if exists public.sign_off_opd_visit(
  uuid, public.encounter_disposition, jsonb, timestamptz, text, jsonb, uuid, text, timestamptz, text
);

create or replace function public.sign_off_opd_visit(
  p_encounter_id      uuid,
  p_disposition       public.encounter_disposition,
  p_order             jsonb,
  p_discharged_at     timestamptz default null,
  p_discharge_summary text        default null,
  p_execution         jsonb       default null,
  p_clinic_id         uuid        default null,
  p_clinic_name       text        default null,
  p_opd_follow_up_at  timestamptz default null,
  p_opd_reason        text        default null,
  p_next_visit_orders jsonb       default '[]'::jsonb
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_type     text;
  v_before   uuid[];
  v_order_id uuid;
  v_follow   uuid;
  v_next     jsonb;
begin
  if auth.uid() is null then
    raise exception 'Signing off a visit requires a signed-in user.'
      using errcode = '42501';
  end if;

  select type::text into v_type from public.encounters where id = p_encounter_id;
  if not found then
    raise exception 'Visit % was not found.', p_encounter_id using errcode = 'P0002';
  end if;
  if v_type <> 'opd' then
    raise exception 'Only an outpatient visit is signed off here.' using errcode = '22023';
  end if;
  if p_disposition not in ('dischargeHome', 'scheduleOpd') then
    raise exception 'An outpatient visit is signed off home or back to the clinic; escalate it otherwise.'
      using errcode = '22023';
  end if;
  if coalesce(p_order ->> 'category', '') <> 'disposition' then
    raise exception 'Sign-off places a disposition order.' using errcode = '22023';
  end if;

  -- The order, as place_orders places one; found again as the disposition
  -- order on the visit that was not there before.
  select coalesce(array_agg(id), '{}') into v_before
    from public.actions
   where encounter_id = p_encounter_id and category = 'disposition';

  perform public.place_orders(p_encounter_id, jsonb_build_array(p_order), '[]'::jsonb);

  select id into v_order_id
    from public.actions
   where encounter_id = p_encounter_id
     and category = 'disposition'
     and not (id = any (v_before));
  if v_order_id is null then
    raise exception 'The disposition order was not placed.';
  end if;

  -- Carried out; a refusal here undoes the order above with it.
  v_follow := public.execute_encounter_discharge(
    p_encounter_id         => p_encounter_id,
    p_disposition          => p_disposition,
    p_disposition_order_id => v_order_id,
    p_discharged_at        => p_discharged_at,
    p_discharge_summary    => p_discharge_summary,
    p_execution            => p_execution,
    p_clinic_id            => p_clinic_id,
    p_clinic_name          => p_clinic_name,
    p_opd_follow_up_at     => p_opd_follow_up_at,
    p_opd_reason           => p_opd_reason
  );

  -- Added (20261127100000): what to do at the next visit, held on the
  -- return visit until it is checked in. Each is held whatever the row
  -- says, and starts as it was written (releaseStatus) on arrival.
  if jsonb_array_length(coalesce(p_next_visit_orders, '[]'::jsonb)) > 0 then
    if v_follow is null then
      raise exception 'Orders for the next visit need a return visit; choose when the patient comes back.'
        using errcode = '22023';
    end if;
    select jsonb_agg(
             o || jsonb_build_object(
               'status',  'held',
               'details', coalesce(o -> 'details', '{}'::jsonb) || jsonb_build_object(
                 'releaseStatus', coalesce(nullif(o -> 'details' ->> 'releaseStatus', ''),
                                           nullif(o ->> 'status', ''), 'requested'),
                 'holdUntil',     coalesce(nullif(o -> 'details' ->> 'holdUntil', ''),
                                           'Arrival for the next visit'),
                 'releaseOn',     'arrival')))
      into v_next
      from jsonb_array_elements(p_next_visit_orders) as o
     where coalesce(o ->> 'category', '') in ('laboratory', 'radiology');
    if v_next is not null then
      perform public.place_orders(v_follow, v_next, '[]'::jsonb);
    end if;
  end if;

  return v_follow;
end;
$$;

comment on function public.sign_off_opd_visit(
  uuid, public.encounter_disposition, jsonb, timestamptz, text, jsonb, uuid, text, timestamptz, text, jsonb
) is
  'Signs an outpatient visit off: places its disposition order (home, or back to the clinic) and '
  'carries it out with execute_encounter_discharge, in one transaction. Returns the return visit''s id, if any.';

revoke execute on function public.sign_off_opd_visit(
  uuid, public.encounter_disposition, jsonb, timestamptz, text, jsonb, uuid, text, timestamptz, text, jsonb
) from public, anon;
grant execute on function public.sign_off_opd_visit(
  uuid, public.encounter_disposition, jsonb, timestamptz, text, jsonb, uuid, text, timestamptz, text, jsonb
) to authenticated, service_role;
