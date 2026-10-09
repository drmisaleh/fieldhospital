-- Migration: 20261224300001_ultrasound_is_a_doctors_and_only_a_bedside_study_is_booked.sql
-- Description: Ultrasound is a doctor's examination; eFAST is recorded, not
-- requested; and only a study done at the bedside is booked for a time.
--
-- Every imaging order went to the radiographers, ultrasound included, and
-- any radiology order could be scheduled. Since 20261224300000 an order
-- carries its catalog study's performer (details.performedBy), where it is
-- done (details.availability) and whether it is portable (details.portable).
--
--   - perform_ultrasound is new: who may perform and report an ultrasound,
--     and record an eFAST. admin, doctor and surgeon hold it; a site that
--     wants only its trained sonographers to hold it takes it off the role.
--   - imaging_performer(details) reads who performs an order: its
--     performedBy, else - for an order from before the catalog - its
--     modality: ultrasound and echo are a doctor's (as the app reads it,
--     RadiologyActionOrder._performerByModality).
--   - guard_imaging_order: a doctor's study is reported only by someone who
--     holds perform_ultrasound; what was ordered (the study, its performer,
--     here or referred) is not rewritten after it is placed; and a catalog
--     study is scheduled only when it is a radiographer's, done here, at the
--     bedside.
--   - guard_critical_finding: the doctor who performed an ultrasound marks
--     its critical finding, as imaging staff mark theirs.
--   - notify_on_action_lifecycle: a doctor's ultrasound is asked of the
--     doctors who perform it; a referral and a study recorded done alert no
--     department; nobody is told their own report is ready.
--   - record_bedside_imaging(encounter, order, critical response): the
--     examining doctor records a point-of-care study (eFAST) done, and
--     signed off by them, in one step. It was requested of the radiographers
--     and waited for a report nobody there would write.

-- ---------------------------------------------------------------------------
-- 1. Permission
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['perform_ultrasound']) as code
),
updated_at = now()
where id in ('admin', 'doctor', 'surgeon');

-- ---------------------------------------------------------------------------
-- 2. Who performs an order
-- ---------------------------------------------------------------------------
create or replace function public.imaging_performer(p_details jsonb)
returns text
language sql
immutable
set search_path = public
as $fn$
  select coalesce(
    nullif(p_details ->> 'performedBy', ''),
    case
      when lower(coalesce(p_details ->> 'modality', '')) ~ '(ultrasound|fast|doppler|echo)'
        then 'clinician'
      else 'radiographer'
    end
  );
$fn$;

comment on function public.imaging_performer(jsonb) is
  'Who performs an imaging order: radiographer or clinician (a doctor).';

-- ---------------------------------------------------------------------------
-- 3. The guard
-- ---------------------------------------------------------------------------
create or replace function public.guard_imaging_order()
returns trigger
language plpgsql
set search_path = public
as $fn$
declare
  v_key      text;
  v_done_new boolean;
  v_done_old boolean := false;
  v_details  jsonb := coalesce(new.details, '{}'::jsonb);
begin
  -- Migrations and the service role.
  if auth.uid() is null or new.category <> 'radiology' then
    return new;
  end if;

  -- What was ordered stands: cancel and order again to change it.
  if tg_op = 'UPDATE' then
    foreach v_key in array array['studyCode', 'performedBy', 'availability'] loop
      if coalesce(old.details, '{}'::jsonb) ? v_key
         and (v_details -> v_key) is distinct from (old.details -> v_key) then
        raise exception 'What was ordered is not changed once placed: cancel the order and place another.'
          using errcode = '42501';
      end if;
    end loop;
    v_done_old := lower(coalesce(old.status, '')) in ('completed', 'reported')
                  or nullif(old.details ->> 'completedAt', '') is not null;
  end if;

  -- A doctor's study is reported by a doctor who performs ultrasound.
  v_done_new := lower(coalesce(new.status, '')) in ('completed', 'reported')
                or nullif(v_details ->> 'completedAt', '') is not null;
  if v_done_new and not v_done_old
     and public.imaging_performer(v_details) = 'clinician'
     and not public.has_permission('perform_ultrasound') then
    raise exception 'An ultrasound is reported by a doctor who performs ultrasound.'
      using errcode = '42501';
  end if;

  -- Only a radiographer's study done here at the bedside is booked.
  if lower(coalesce(new.status, '')) = 'scheduled'
     and (tg_op = 'INSERT' or lower(coalesce(old.status, '')) <> 'scheduled')
     and v_details ? 'studyCode'
     and not (coalesce((v_details ->> 'portable')::boolean, false)
              and public.imaging_performer(v_details) = 'radiographer'
              and coalesce(v_details ->> 'availability', 'in_house') = 'in_house') then
    raise exception 'Only a study done at the bedside is booked for a time; a department study is done as the patient arrives.'
      using errcode = 'P0001';
  end if;

  return new;
end;
$fn$;

comment on function public.guard_imaging_order() is
  'A doctor''s ultrasound is reported by perform_ultrasound; what was ordered '
  'is not rewritten; only a bedside study is scheduled.';

drop trigger if exists actions_guard_imaging_order on public.actions;
create trigger actions_guard_imaging_order
  before insert or update on public.actions
  for each row execute function public.guard_imaging_order();

-- ---------------------------------------------------------------------------
-- 4. Critical findings: the performing doctor's too
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.guard_critical_finding()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_old text;
begin
  -- Migrations and the service role.
  if auth.uid() is null or new.category <> 'radiology' then
    return new;
  end if;
  -- A plpgsql IF ends its condition at the first THEN, so not a CASE there.
  if tg_op = 'UPDATE' then
    v_old := public.imaging_critical_finding(old.details);
  end if;
  if public.imaging_critical_finding(new.details) is not distinct from v_old then
    return new;
  end if;
  -- Changed (20261224300001): a doctor's ultrasound is reported, critical
  -- finding and all, by the doctor who performed it.
  if not (public.has_permission('upload_imaging')
          or (public.imaging_performer(new.details) = 'clinician'
              and public.has_permission('perform_ultrasound'))) then
    raise exception 'A critical finding is marked or cleared by imaging staff, with the report.'
      using errcode = '42501';
  end if;
  return new;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 5. Who is told
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.notify_on_action_lifecycle()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  elsif public.imaging_performer(new.details) = 'clinician' then
    -- Changed (20261224300001): a doctor's ultrasound is asked of the
    -- doctors who perform ultrasound, not of the radiographers.
    v_label := 'Ultrasound';
    v_perm  := 'perform_ultrasound';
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
    -- Added (20261224300001): a study referred to another hospital is not
    -- this hospital's to do, and one recorded by the doctor who performed
    -- it at the bedside (eFAST) arrives done.
    if new.category = 'radiology'
       and (coalesce(new.details ->> 'availability', 'in_house') = 'referral'
            or lower(coalesce(new.status, '')) in ('completed', 'reported')) then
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
    -- Added (20261224300001): the doctor who reported their own ultrasound
    -- is not told it is ready.
    if new.category = 'radiology' and v_orderer = auth.uid() then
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
$function$;

-- ---------------------------------------------------------------------------
-- 6. Recording a point-of-care study
-- ---------------------------------------------------------------------------
create or replace function public.record_bedside_imaging(
  p_encounter_id      uuid,
  p_action            jsonb,
  p_critical_response text default null
)
returns uuid
language plpgsql
set search_path = public
as $fn$
declare
  v_plan_id  uuid;
  v_plan     public.plans;
  v_study    public.imaging_studies;
  v_details  jsonb := coalesce(p_action -> 'details', '{}'::jsonb);
  v_id       uuid := gen_random_uuid();
  v_now      timestamptz := date_trunc('milliseconds', now());
  v_name     text;
  v_response text := nullif(btrim(p_critical_response), '');
begin
  if auth.uid() is null then
    raise exception 'Sign in to record a study.' using errcode = '42501';
  end if;
  if not public.has_permission('perform_ultrasound') then
    raise exception 'A bedside ultrasound is recorded by a doctor who performs ultrasound.'
      using errcode = '42501';
  end if;
  if not public.has_permission('create_clinical_plan') then
    raise exception 'Recording a study is for whoever may place orders.'
      using errcode = '42501';
  end if;

  select * into v_study from public.imaging_studies
   where code = v_details ->> 'studyCode';
  if not found or not v_study.is_active or not v_study.point_of_care then
    raise exception 'That study is not one recorded at the bedside.'
      using errcode = '22023';
  end if;
  if nullif(btrim(coalesce(v_details ->> 'reportSummary', '')), '') is null then
    raise exception 'Record what was found.' using errcode = '22023';
  end if;
  if public.imaging_critical_finding(v_details) is not null and v_response is null then
    raise exception 'A critical finding is recorded with what was done about it.'
      using errcode = 'P0001';
  end if;

  v_plan_id := public.order_list_for_encounter(p_encounter_id);
  select * into v_plan from public.plans where id = v_plan_id;
  select name into v_name from public.profiles where id = auth.uid();

  -- What the catalog says of the study, whatever the order said.
  v_details := v_details || jsonb_build_object(
    'studyCode',    v_study.code,
    'performedBy',  'clinician',
    'availability', 'in_house',
    'portable',     true,
    'completedAt',  v_now,
    'performedById', auth.uid(),
    'performedByName', coalesce(v_name, 'Staff')
  );

  insert into public.actions
  select * from jsonb_populate_record(
    null::public.actions,
    p_action || jsonb_build_object(
      'id',              v_id,
      'plan_id',         v_plan_id,
      'patient_id',      v_plan.patient_id,
      'encounter_id',    v_plan.encounter_id,
      'category',        'radiology',
      'status',          'completed',
      'requested_by_id', auth.uid()::text,
      'details',         v_details,
      'created_at',      v_now,
      'updated_at',      v_now
    )
  );

  -- Signed off as it is recorded: the doctor who performed it has seen it.
  perform set_config('app.reviewing_result', v_id::text, true);
  update public.actions
     set details = details || jsonb_build_object(
                    'resultReviewedAt', v_now,
                    'resultReviewedById', auth.uid(),
                    'resultReviewedBy', coalesce(v_name, 'Staff'),
                    'resultReviewedFor', v_now
                  )
                  || case when v_response is not null
                       then jsonb_build_object('resultReviewCriticalResponse', v_response)
                       else '{}'::jsonb
                     end
   where id = v_id;
  perform set_config('app.reviewing_result', '', true);

  return v_id;
end;
$fn$;

comment on function public.record_bedside_imaging(uuid, jsonb, text) is
  'The examining doctor records a point-of-care study (eFAST) done and '
  'signed off by them.';

revoke execute on function public.record_bedside_imaging(uuid, jsonb, text) from public, anon;
grant execute on function public.record_bedside_imaging(uuid, jsonb, text) to authenticated;
revoke execute on function public.imaging_performer(jsonb) from public, anon;
grant execute on function public.imaging_performer(jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- 7. Assertion
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from public.roles
     where id = 'admin' and permissions @> array['perform_ultrasound']
  ) then
    raise exception 'admin does not hold perform_ultrasound.';
  end if;
end $$;
