-- An outpatient visit is signed off in one transaction.
--
-- Sign-off was two requests: place_orders for the disposition order (home,
-- or back to the clinic on a date), then execute_encounter_discharge to
-- carry it out. When the second failed - an undecided follow-up, a lost
-- connection - the first had already left an open disposition order on the
-- visit, and trying again placed a second one.
--
-- sign_off_opd_visit does both inside one function, so one transaction:
-- the order is placed exactly as place_orders places it (same row shape,
-- same checks, as the calling user), then executed exactly as
-- execute_encounter_discharge executes one. Either both happen or neither
-- does. Escalation (admission, transfer, referral) keeps its two steps on
-- purpose: its order is carried out later, in the discharge dialog.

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
  p_opd_reason        text        default null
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
  return public.execute_encounter_discharge(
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
end;
$$;

comment on function public.sign_off_opd_visit(
  uuid, public.encounter_disposition, jsonb, timestamptz, text, jsonb, uuid, text, timestamptz, text
) is
  'Signs an outpatient visit off: places its disposition order (home, or back to the clinic) and '
  'carries it out with execute_encounter_discharge, in one transaction. Returns the return visit''s id, if any.';

revoke execute on function public.sign_off_opd_visit(
  uuid, public.encounter_disposition, jsonb, timestamptz, text, jsonb, uuid, text, timestamptz, text
) from public, anon;
grant execute on function public.sign_off_opd_visit(
  uuid, public.encounter_disposition, jsonb, timestamptz, text, jsonb, uuid, text, timestamptz, text
) to authenticated, service_role;
