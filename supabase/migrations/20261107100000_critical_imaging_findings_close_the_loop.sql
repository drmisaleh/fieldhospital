-- Migration: 20261107100000_critical_imaging_findings_close_the_loop.sql
-- Description: An imaging report's critical finding raises a critical alert,
--              and is signed off with what was done about it - as a critical
--              lab value has been since 20261009100000.
--
-- A tension pneumothorax on a chest film was reported like a normal one: the
-- orderer had a "result ready" notice at 'warning' at most
-- (20260908150000), and review_result signed it off with nothing asked. Now:
--
--   - The report says what is critical: details.criticalFinding, in the
--     radiographer's or radiologist's words ("Left tension pneumothorax").
--     Absent, or empty, when nothing is. Only imaging staff (upload_imaging)
--     set, change or clear it: a clinician cannot clear one to sign it off
--     without an answer (actions_guard_critical_finding).
--   - A report saved with one raises one critical alert: to whoever ordered
--     it, and to whoever may place orders on duty now (every holder when
--     nobody able is rostered), as a critical lab value does. It blocks their
--     screen until acknowledged, and escalate_unacknowledged widens it after
--     15 minutes like any other critical alert. A report entered again with a
--     finding alerts again: it is a new report.
--   - review_result refuses a report with a critical finding without what
--     was done about it, and stamps the answer as
--     resultReviewCriticalResponse, as for a lab. Signing it off
--     acknowledges the reviewer's own alerts for it.
--
-- No column changes: the finding lives in actions.details, beside the report
-- it belongs to.
-- ---------------------------------------------------------------------------


-- ---------------------------------------------------------------------------
-- 1. Whether an imaging order's report holds a critical finding
-- ---------------------------------------------------------------------------
create or replace function public.imaging_critical_finding(p_details jsonb)
returns text
language sql
immutable
set search_path = public
as $$
  select nullif(btrim(coalesce(p_details ->> 'criticalFinding', '')), '');
$$;

comment on function public.imaging_critical_finding(jsonb) is
  'An imaging order''s critical finding, from its details; null when none.';

revoke execute on function public.imaging_critical_finding(jsonb) from public, anon;
grant execute on function public.imaging_critical_finding(jsonb) to authenticated, service_role;


-- ---------------------------------------------------------------------------
-- 2. Only imaging staff set, change or clear it
-- ---------------------------------------------------------------------------
create or replace function public.guard_critical_finding()
returns trigger
language plpgsql
set search_path = public
as $$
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
  if not public.has_permission('upload_imaging') then
    raise exception 'A critical finding is marked or cleared by imaging staff, with the report.'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

comment on function public.guard_critical_finding() is
  'Refuses an imaging critical finding set, changed or cleared by anyone '
  'without upload_imaging.';

drop trigger if exists actions_guard_critical_finding on public.actions;
create trigger actions_guard_critical_finding
  before insert or update on public.actions
  for each row execute function public.guard_critical_finding();


-- ---------------------------------------------------------------------------
-- 3. A critical finding raises a critical alert
--
-- On the report that carries it: when the finding appears or changes, or the
-- report is entered again (a new completedAt) still holding one. The dedupe
-- suffix is the order and its report's time, so saving the same report twice
-- alerts once.
-- ---------------------------------------------------------------------------
create or replace function public.notify_on_critical_imaging_finding()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_finding text := public.imaging_critical_finding(new.details);
  v_patient text;
begin
  if new.category <> 'radiology' or v_finding is null then
    return null;
  end if;
  if tg_op = 'UPDATE'
     and public.imaging_critical_finding(old.details) is not distinct from v_finding
     and (old.details -> 'completedAt') is not distinct from (new.details -> 'completedAt') then
    return null;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;

  perform public.notify_users(
    p_recipients    => (
      select coalesce(array_agg(distinct x), '{}'::uuid[])
        from unnest(
               public.responders_with_permission('create_clinical_plan')
               || array[public.try_uuid(new.requested_by_id)]
             ) as x
       where x is not null
    ),
    p_category      => 'imaging_critical',
    p_severity      => 'critical',
    p_title         => 'Critical finding: ' || coalesce(v_patient, 'a patient')
                       || ' - ' || new.title,
    p_body          => v_finding,
    p_dedupe_suffix => new.id::text || ':' || coalesce(new.details ->> 'completedAt', ''),
    p_patient_id    => new.patient_id,
    p_encounter_id  => new.encounter_id,
    p_source_table  => 'actions',
    p_source_id     => new.id,
    p_action_route  => '/encounters/' || new.encounter_id::text || '/orders'
  );
  return null;
end;
$$;

comment on function public.notify_on_critical_imaging_finding() is
  'Raises one critical alert for an imaging report saved with a critical '
  'finding, to its orderer and whoever may place orders on duty.';

revoke execute on function public.notify_on_critical_imaging_finding() from public, anon;

drop trigger if exists actions_notify_critical_imaging on public.actions;
create trigger actions_notify_critical_imaging
  after insert or update on public.actions
  for each row execute function public.notify_on_critical_imaging_finding();


-- ---------------------------------------------------------------------------
-- 4. Signing a report off, with what was done about a critical finding
--
-- As 20261009100000, with two changes: an imaging report with a critical
-- finding is critical, and signing one off acknowledges the reviewer's
-- alerts for it (source 'actions') as well as a lab's (source 'lab_results').
-- ---------------------------------------------------------------------------
create or replace function public.review_result(
  p_action_id         uuid,
  p_critical_response text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action   public.actions;
  v_details  jsonb;
  v_name     text;
  v_critical boolean;
  v_response text := nullif(btrim(p_critical_response), '');
begin
  if auth.uid() is null then
    raise exception 'Sign in to review a result.' using errcode = '42501';
  end if;
  if not public.has_permission('create_clinical_plan') then
    raise exception 'Reviewing a result is for whoever may place orders.'
      using errcode = '42501';
  end if;

  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That request no longer exists.' using errcode = 'P0002';
  end if;
  if v_action.category not in ('laboratory', 'radiology') then
    raise exception 'Only a laboratory or imaging result is reviewed.'
      using errcode = '22023';
  end if;

  v_details := coalesce(v_action.details, '{}'::jsonb);
  if not (v_action.status in ('completed', 'reported') or v_details ? 'completedAt') then
    raise exception 'There is no result to review yet.' using errcode = 'P0001';
  end if;

  -- This result has been reviewed already; the first review stands.
  if (v_details ->> 'resultReviewedAt') is not null
     and (v_details -> 'resultReviewedFor') is not distinct from (v_details -> 'completedAt') then
    return;
  end if;

  v_critical := case v_action.category
                  when 'laboratory' then public.lab_result_is_critical(v_action.id)
                  else public.imaging_critical_finding(v_details) is not null
                end;
  if v_critical and v_response is null then
    raise exception 'A critical result is signed off with what was done about it.'
      using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.reviewing_result', v_action.id::text, true);
  update public.actions
     set details = (v_details - 'resultReviewBackfilled' - 'resultReviewCriticalResponse')
                   || jsonb_build_object(
                        'resultReviewedAt', date_trunc('milliseconds', now()),
                        'resultReviewedById', auth.uid(),
                        'resultReviewedBy', coalesce(v_name, 'Staff'),
                        'resultReviewedFor', v_details -> 'completedAt'
                      )
                   || case when v_critical
                        then jsonb_build_object('resultReviewCriticalResponse', v_response)
                        else '{}'::jsonb
                      end,
         updated_at = now()
   where id = v_action.id;
  perform set_config('app.reviewing_result', '', true);

  -- The reviewer has acted on it: their own alerts for it, and the
  -- escalations of them, are acknowledged.
  update public.notifications
     set acknowledged_at = now(),
         read_at = coalesce(read_at, now())
   where recipient_id = auth.uid()
     and severity = 'critical'
     and acknowledged_at is null
     and (
       (source_table = 'lab_results'
        and source_id in (select id from public.lab_results where action_id = v_action.id))
       or (source_table = 'actions' and source_id = v_action.id)
     );
end;
$$;

comment on function public.review_result(uuid, text) is
  'Signs off a laboratory or imaging result: who reviewed it, when, and which '
  'result it was; for a critical one - a critical lab value or an imaging '
  'critical finding - what was done about it. For whoever may place orders.';

revoke execute on function public.review_result(uuid, text) from public, anon;
grant execute on function public.review_result(uuid, text) to authenticated, service_role;

notify pgrst, 'reload schema';
