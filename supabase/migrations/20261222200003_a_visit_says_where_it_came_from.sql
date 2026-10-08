-- A visit says where it came from, apart from where it went.
--
-- encounters.referred_hospital_name held two different hospitals. The ER
-- desk wrote the hospital that sent the patient there; the discharge
-- (execute_encounter_discharge) wrote the hospital the patient was sent on
-- to, and cleared it for any other way of leaving. So the hospital that
-- referred a patient in was lost at discharge, and until then a visit read
-- as "Referred to <the hospital that sent them>". The inpatient board even
-- showed it as the patient's diagnosis.
--
-- referring_facility now holds where the patient came from;
-- referred_hospital_name keeps only where they were sent. Rows are moved
-- across where the old value can only have been the referring hospital
-- (no referral out recorded), and the referral text "Other Hospital: X"
-- fills referring_facility where it is empty. start_er_visit writes the new
-- column.

alter table public.encounters add column if not exists referring_facility text;

update public.encounters
   set referring_facility = nullif(trim(substr(referral_source, length('Other Hospital: ') + 1)), '')
 where referring_facility is null
   and referral_source like 'Other Hospital: %';

update public.encounters
   set referring_facility = coalesce(referring_facility, referred_hospital_name),
       referred_hospital_name = null
 where referred_hospital_name is not null
   and disposition is distinct from 'referToHospital'
   and referral_source like 'Other Hospital%';

create or replace function public.start_er_visit(
  p_visit jsonb,
  p_vitals jsonb default null,
  p_measurements jsonb default null,
  p_second_visit boolean default false,
  p_request_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_prior jsonb;
  v_patient uuid := nullif(p_visit ->> 'patient_id', '')::uuid;
  v_at timestamptz := coalesce(nullif(p_visit ->> 'timestamp', '')::timestamptz, now());
  v_open public.encounters%rowtype;
  v_icrc text := nullif(trim(coalesce(p_visit ->> 'icrc_id', '')), '');
  v_id uuid;
begin
  if v_uid is null then
    raise exception 'Sign in to register a patient.' using errcode = '42501';
  end if;
  if not public.has_permission('create_encounter') then
    raise exception 'Registering an ER visit requires the create_encounter permission.'
      using errcode = '42501';
  end if;

  v_prior := public._pharmacy_request(p_request_id, 'er_visit');
  if v_prior is not null then
    return (select jsonb_build_object('id', e.id, 'icrc_id', e.icrc_id)
              from public.encounters e
             where e.id = (v_prior ->> 'result')::uuid);
  end if;

  if v_patient is null or not exists (select 1 from public.patients where id = v_patient) then
    raise exception 'Choose the patient first.';
  end if;
  if v_at > now() + interval '5 minutes' then
    raise exception 'The arrival time is in the future.' using hint = 'arrival_in_future';
  end if;

  if not coalesce(p_second_visit, false) then
    select * into v_open
      from public.encounters e
     where e.patient_id = v_patient
       and e.type = 'er'
       and e.discharge_date_time is null
       and e.cancelled_at is null
       and coalesce(e.is_no_show, false) = false
     order by e."timestamp" desc
     limit 1;
    if found then
      raise exception 'This patient already has an open ER visit.'
        using hint = 'open_er_visit', detail = v_open.id::text;
    end if;
  end if;

  if p_vitals is not null and not public.has_permission('record_vitals') then
    raise exception 'Recording vitals requires the record_vitals permission: leave them for the nurse.'
      using errcode = '42501';
  end if;
  if p_measurements is not null and not public.has_permission('record_anthropometrics') then
    raise exception 'Recording measurements requires the record_anthropometrics permission.'
      using errcode = '42501';
  end if;

  v_icrc := coalesce(v_icrc, public.next_icrc_id(public.hospital_day(v_at)));

  insert into public.encounters (
    patient_id, type, "timestamp", created_by, icrc_id, triage_level,
    casualty_tag, referral_source, referring_facility, arrival_mode,
    arrival_mobility, accompanied_by, service_line_id, er_room_id
  ) values (
    v_patient, 'er', v_at, v_uid::text, v_icrc,
    nullif(p_visit ->> 'triage_level', '')::public.er_triage_level,
    nullif(p_visit ->> 'casualty_tag', ''),
    nullif(p_visit ->> 'referral_source', ''),
    nullif(trim(coalesce(p_visit ->> 'referring_facility', '')), ''),
    nullif(p_visit ->> 'arrival_mode', ''),
    nullif(p_visit ->> 'arrival_mobility', ''),
    nullif(p_visit ->> 'accompanied_by', ''),
    nullif(p_visit ->> 'service_line_id', '')::uuid,
    nullif(p_visit ->> 'er_room_id', '')::uuid
  )
  returning id into v_id;

  if p_vitals is not null then
    insert into public.vitals (
      patient_id, encounter_id, "timestamp", temperature, heart_rate,
      blood_pressure, spo2, created_by, taken_by, is_critical, critical_summary
    ) values (
      v_patient, v_id, v_at,
      nullif(p_vitals ->> 'temperature', '')::numeric,
      nullif(p_vitals ->> 'heart_rate', '')::int,
      nullif(p_vitals ->> 'blood_pressure', ''),
      nullif(p_vitals ->> 'spo2', '')::int,
      v_uid::text, v_uid::text,
      coalesce((p_vitals ->> 'is_critical')::boolean, false),
      nullif(p_vitals ->> 'critical_summary', '')
    );
  end if;

  if p_measurements is not null then
    insert into public.anthropometrics (
      patient_id, encounter_id, "timestamp", weight, height, muac,
      recorded_by_id, created_by
    ) values (
      v_patient, v_id, v_at,
      nullif(p_measurements ->> 'weight', '')::numeric,
      nullif(p_measurements ->> 'height', '')::numeric,
      nullif(p_measurements ->> 'muac', '')::numeric,
      v_uid::text, v_uid::text
    );
  end if;

  perform public._pharmacy_request_done(p_request_id, v_id);
  return jsonb_build_object('id', v_id, 'icrc_id', v_icrc);
end;
$$;

revoke all on function public.start_er_visit(jsonb, jsonb, jsonb, boolean, uuid) from public, anon;
grant execute on function public.start_er_visit(jsonb, jsonb, jsonb, boolean, uuid) to authenticated;
