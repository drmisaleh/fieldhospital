-- A visit opened in error is closed, and sign-off needs a diagnosis.
--
-- Epic signs a wrongly opened encounter off with its "Erroneous Encounter"
-- SmartSet so it leaves the provider's open charts. Here a visit called in
-- by mistake (the wrong patient, a duplicate) could only be signed off as
-- if it were care given, with a disposition and a return visit, or left
-- open for ever. set_opd_visit_state now cancels a visit in consultation
-- too - the app's "Opened in Error", with that reason - but only while it
-- holds nothing clinical: no live order, no signed note, no diagnosis. A
-- visit with any of those was a visit, and is signed off.
--
-- The diagnosis at sign-off is the app's to ask (the sign-off bar); the
-- server's discharge does not require one, so an escalation or a legacy
-- path is not stranded.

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
