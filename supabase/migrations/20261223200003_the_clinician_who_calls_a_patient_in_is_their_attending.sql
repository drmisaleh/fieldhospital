-- The clinician who calls an outpatient in is their attending.
--
-- "My patients" on the OPD board lists the visits whose attending is the
-- viewer. A walk-in's attending is whoever registered it - the desk clerk -
-- unless the desk named a clinician, and calling the patient in never
-- changed it: a doctor who called in a morning of walk-ins found "My
-- patients" empty, and the Inbox's Open Visits (attending = me) missed
-- every one of them.
--
-- Calling a patient in (set_opd_visit_state, inConsultation) now makes the
-- caller the attending when the caller writes plans (create_clinical_plan)
-- and the visit's attending does not - a clerk, a nurse, or nobody. A
-- visit booked with a doctor keeps that doctor; handing it over is still
-- set_encounter_attending's. As 20261223200000 otherwise.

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
        -- Added (20261223200003): the clinician who calls the patient in is
        -- their attending, unless a clinician already is - the doctor the
        -- visit was booked with keeps it.
        if public.has_permission('create_clinical_plan')
           and (v_enc.attending_id is null
                or not (v_enc.attending_id = any (public.users_with_permission('create_clinical_plan')))) then
          perform set_config('app.attending_encounter', v_enc.id::text, true);
          update public.encounters
             set attending_id     = auth.uid(),
                 attending_set_at = v_now,
                 attending_set_by = auth.uid()
           where id = v_enc.id;
          perform set_config('app.attending_encounter', '', true);
        end if;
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
  'Checks an outpatient visit in (waiting), rooms it (ready, with p_room), calls it in (inConsultation, '
  'taking it as attending when its attending is not a clinician), marks a booking a noShow, cancels it with '
  'a reason, or restores a no-show or cancellation. With p_expected, refuses when the visit is no longer in '
  'that state. Returns the new state.';

revoke execute on function public.set_opd_visit_state(uuid, text, text, text, text) from public, anon;
grant execute on function public.set_opd_visit_state(uuid, text, text, text, text) to authenticated;
