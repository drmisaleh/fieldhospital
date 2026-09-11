-- Migration: 20260911010000_execute_disposition_order_optional_disposition.sql
-- Description: Allow executing disposition orders without explicitly re-specifying the disposition,
-- and ensure that executing a disposition stamps the discharge (or transfer) on the encounter.

create or replace function public.execute_disposition_order(
  p_action_id     uuid,
  p_disposition   public.encounter_disposition default null,
  p_discharged_at timestamptz default now(),
  p_checklist     jsonb default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_category  public.action_category;
  v_status    text;
  v_encounter uuid;
  v_details   jsonb;
  v_raw       text;
  v_ordered   text;
begin
  if auth.uid() is null then
    raise exception 'Executing a disposition order requires a signed-in user.'
      using errcode = '42501';
  end if;

  if not (public.has_permission('close_encounter')
          or public.has_permission('create_clinical_plan')
          or public.has_permission('nursing_care_plans')) then
    raise exception 'You do not have permission to execute disposition orders.'
      using errcode = '42501';
  end if;

  select category, status, encounter_id, details
    into v_category, v_status, v_encounter, v_details
    from public.actions
   where id = p_action_id
     for update;

  if not found then
    raise exception 'Disposition order % was not found.', p_action_id
      using errcode = 'P0002';
  end if;

  if v_category <> 'disposition' then
    raise exception 'Order % is a % order, not a disposition order.',
      p_action_id, v_category
      using errcode = '22023';
  end if;

  if v_status in ('executed', 'completed', 'cancelled', 'discontinued') then
    raise exception 'This disposition order is already %.', v_status
      using errcode = '22023';
  end if;

  -- The disposition as ordered, read the way DispositionActionOrder.fromMap
  -- reads it: the current key or the two older ones, case-insensitive, the old
  -- admission values folded into inpatientAdmission, anything else
  -- dischargeHome.
  v_raw := coalesce(
    v_details ->> 'disposition',
    v_details ->> 'dispositionType',
    v_details ->> 'dischargeType'
  );
  v_ordered := case
    when lower(v_raw) in ('proceededtoadmission', 'scheduledadmission')
      then 'inpatientAdmission'
    else coalesce(
      (select e::text
         from unnest(enum_range(null::public.encounter_disposition)) as e
        where lower(e::text) = lower(v_raw)),
      'dischargeHome')
  end;

  -- If disposition wasn't explicitly passed, use what was ordered.
  if p_disposition is null then
    p_disposition := v_ordered::public.encounter_disposition;
  end if;

  -- A nurse carries the order out as written. Sending the patient somewhere
  -- else is a clinical decision, so it takes the authority to discharge.
  if p_disposition::text <> v_ordered
     and not public.has_permission('close_encounter') then
    raise exception
      'This order is for %; carrying out a different disposition requires the close_encounter permission.',
      v_ordered
      using errcode = '42501';
  end if;

  update public.actions
     set status     = 'executed',
         details    = coalesce(details, '{}'::jsonb)
                      || jsonb_build_object(
                           'executedById', auth.uid()::text,
                           'executedAt',   now())
                      || case
                           when p_checklist is null
                             or jsonb_typeof(p_checklist) = 'null'
                             then '{}'::jsonb
                           else jsonb_build_object('checklistItems', p_checklist)
                         end,
         updated_at = now()
   where id = p_action_id;

  -- An internal transfer moves the patient within the hospital and leaves the
  -- encounter open, but updates bed/ward. All other dispositions record a discharge.
  if p_disposition = 'internalTransfer' then
    update public.encounters
       set ward_number = coalesce(v_details ->> 'targetWardName', v_details ->> 'targetDepartment', v_details ->> 'targetWardId', ward_number),
           bed_number  = coalesce(v_details ->> 'bedNumber', bed_number)
     where id = v_encounter;
  else
    perform set_config('app.discharge_order_encounter', v_encounter::text, true);
    update public.encounters
       set discharge_date_time    = coalesce(p_discharged_at, now()),
           disposition            = p_disposition,
           discharged_by_id       = auth.uid()::text,
           referred_hospital_name = case
             when p_disposition = 'referToHospital'
               then coalesce(v_details ->> 'targetDepartment', v_details ->> 'receivingFacility')
             else referred_hospital_name
           end
     where id = v_encounter;
    perform set_config('app.discharge_order_encounter', '', true);
  end if;
end;
$$;

comment on function public.execute_disposition_order(uuid, public.encounter_disposition, timestamptz, jsonb) is
  'Marks an open disposition order executed and, unless it is an internal '
  'transfer, records the discharge it orders - the one way a caller without '
  'close_encounter can discharge a patient.';

revoke execute on function public.execute_disposition_order(uuid, public.encounter_disposition, timestamptz, jsonb) from public, anon;
grant execute on function public.execute_disposition_order(uuid, public.encounter_disposition, timestamptz, jsonb) to authenticated;
