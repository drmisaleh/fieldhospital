-- Migration: 20261224300004_the_imaging_worklist_is_read_whole_and_ultrasound_asks_who_is_on.sql
-- Description: From a second review of the radiology portal.
--
--   - radiology_live_orders(p_days): the imaging orders the app works from -
--     open ones, finished ones still to be signed off, the working set's
--     encounters and the last few days - filtered by the database and read
--     in pages. The portal streamed every imaging order ever placed, which
--     the API cuts at 1000 rows (max_rows): past that, open studies would
--     drop out of the worklist unseen. As lab_live_orders (20261221200006).
--   - radiology_done_between(from, to): the studies completed or cancelled
--     in a span, for the portal's record of a day, whenever it was.
--   - notify_on_action_lifecycle: an ultrasound request goes to the doctors
--     on duty who perform it, not to every doctor (20261224300001 asked
--     users_with_permission, which every doctor and surgeon is); and an
--     imaging report written again tells the orderer, as the first did.
--   - guard_imaging_order: a doctor's ultrasound report, once written, is
--     changed only by a doctor who performs ultrasound.
--   - guard_critical_finding: likewise its critical finding; imaging staff
--     mark those of the studies they report, and a referral's is the
--     ordering team's or imaging staff's.

-- ---------------------------------------------------------------------------
-- 1. The worklist
-- ---------------------------------------------------------------------------
create or replace function public.radiology_live_orders(p_days integer default 3)
returns setof jsonb
language sql
stable
security definer
set search_path = public
as $fn$
  select to_jsonb(a)
    from public.actions a
   where a.category = 'radiology'
     and public.is_active_user()
     -- Who may read imaging orders at all (actions_select).
     and (public.has_permission('view_patient_chart')
          or public.has_permission('access_radiology_portal')
          or public.has_permission('upload_imaging'))
     and (lower(a.status) not in ('completed', 'reported', 'cancelled', 'discontinued')
          or a.updated_at > now() - make_interval(days => greatest(coalesce(p_days, 3), 1))
          -- A result nobody has signed off yet, for the results inbox.
          or (lower(a.status) in ('completed', 'reported')
              and coalesce(a.details ->> 'resultReviewedAt', '') = '')
          -- Every order on an encounter in the working set the rest of the
          -- app reads (active in the last 90 days), for its timeline.
          or exists (select 1 from public.encounters e
                      where e.id = a.encounter_id
                        and e.active_until >= now() - interval '90 days'))
   order by a.id
$fn$;

comment on function public.radiology_live_orders(integer) is
  'The imaging orders the app works from: open, unsigned, recent, or on a working-set encounter.';

create or replace function public.radiology_done_between(p_from timestamptz, p_to timestamptz)
returns setof jsonb
language sql
stable
security definer
set search_path = public
as $fn$
  select to_jsonb(a)
    from public.actions a
   where a.category = 'radiology'
     and public.is_active_user()
     and (public.has_permission('view_patient_chart')
          or public.has_permission('access_radiology_portal')
          or public.has_permission('upload_imaging'))
     and lower(a.status) in ('completed', 'reported', 'cancelled', 'discontinued')
     and coalesce(public.try_timestamptz(a.details ->> 'completedAt'), a.updated_at) >= p_from
     and coalesce(public.try_timestamptz(a.details ->> 'completedAt'), a.updated_at) < p_to
   order by a.id
$fn$;

comment on function public.radiology_done_between(timestamptz, timestamptz) is
  'The imaging studies completed or cancelled in [from, to).';

revoke execute on function public.radiology_live_orders(integer) from public, anon;
grant execute on function public.radiology_live_orders(integer) to authenticated;
revoke execute on function public.radiology_done_between(timestamptz, timestamptz) from public, anon;
grant execute on function public.radiology_done_between(timestamptz, timestamptz) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Who is told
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
      -- Changed (20261224300004): an ultrasound is asked of the doctors on
      -- duty who perform it (all of them when nobody is rostered), not of
      -- every doctor in the hospital.
      p_recipients    => case when v_perm = 'perform_ultrasound'
                           then public.responders_with_permission(v_perm)
                           else public.users_with_permission(v_perm)
                         end,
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

  -- Changed (20261224300004): an imaging report written again - completed
  -- anew while already completed - is news to the orderer too.
  if v_new in ('completed', 'reported', 'reviewed')
     and (v_old <> v_new
          or (new.category = 'radiology'
              and (old.details -> 'completedAt') is distinct from (new.details -> 'completedAt'))) then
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
      p_title         => v_label
                         || case when v_old = v_new then ' report amended: ' else ' result ready: ' end
                         || new.title,
      p_body          => v_patient || ' - ' || new.title || ' is '
                         || case when v_old = v_new then 'reported again' else v_new end || '.',
      -- Each report its own notice: an amendment is not the first one again.
      p_dedupe_suffix => new.id::text
                         || case when v_old = v_new
                              then ':' || coalesce(new.details ->> 'completedAt', '')
                              else ''
                            end,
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

-- An amended report changes details, not status: the trigger listens to both.
drop trigger if exists actions_notify_lifecycle on public.actions;
create trigger actions_notify_lifecycle
  after insert or update of status, details on public.actions
  for each row execute function public.notify_on_action_lifecycle();

-- ---------------------------------------------------------------------------
-- 3. Who may change a written ultrasound report
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.guard_imaging_order()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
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

  -- Added (20261224300004): nor is it written again by anyone else - its
  -- findings, critical finding or time - once reported.
  if tg_op = 'UPDATE' and v_done_old
     and public.imaging_performer(v_details) = 'clinician'
     and not public.has_permission('perform_ultrasound')
     and ((v_details -> 'reportSummary') is distinct from (old.details -> 'reportSummary')
          or (v_details -> 'criticalFinding') is distinct from (old.details -> 'criticalFinding')
          or (v_details -> 'efastFindings') is distinct from (old.details -> 'efastFindings')
          or (v_details -> 'completedAt') is distinct from (old.details -> 'completedAt')) then
    raise exception 'An ultrasound report is changed by a doctor who performs ultrasound.'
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

  -- Added (20261224300002): only a study done at another hospital is
  -- referred there.
  if lower(coalesce(new.status, '')) = 'referred'
     and (tg_op = 'INSERT' or lower(coalesce(old.status, '')) <> 'referred')
     and coalesce(v_details ->> 'availability', 'in_house') <> 'referral' then
    raise exception 'Only a study done at another hospital is referred there.'
      using errcode = 'P0001';
  end if;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.guard_critical_finding()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare
  v_old text;
  v_may boolean;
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
  -- Changed (20261224300002): the outside report of a referred study is
  -- entered by the ordering team or imaging staff, finding and all.
  -- Changed (20261224300004): a doctor's ultrasound is the doctors' alone;
  -- imaging staff mark the findings of the studies they report.
  v_may := case
             when coalesce(new.details ->> 'availability', 'in_house') = 'referral' then
               public.has_permission('upload_imaging') or public.has_permission('create_clinical_plan')
             when public.imaging_performer(new.details) = 'clinician' then
               public.has_permission('perform_ultrasound')
             else
               public.has_permission('upload_imaging')
           end;
  if not v_may then
    raise exception 'A critical finding is marked or cleared by imaging staff, with the report.'
      using errcode = '42501';
  end if;
  return new;
end;
$function$;
