-- Migration: 20261224300002_a_study_done_elsewhere_is_referred_and_its_report_entered.sql
-- Description: A study the hospital does not do is referred out, and its
-- outside report entered here.
--
-- CT and MRI are referred to another hospital (imaging_studies.availability
-- = 'referral', 20261224300000). The order is marked referred - with the
-- receiving hospital and any appointment - when the patient is sent, and
-- completed when the outside report is entered, by the ordering team or
-- imaging staff. It is signed off as any result.
--
--   - guard_imaging_order: status referred is a referral's only.
--   - guard_critical_finding: whoever may place orders marks the critical
--     finding of a referred study's outside report, as imaging staff do
--     theirs.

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
$fn$;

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
  -- Changed (20261224300002): the outside report of a referred study is
  -- entered by the ordering team or imaging staff, finding and all.
  if not (public.has_permission('upload_imaging')
          or (public.imaging_performer(new.details) = 'clinician'
              and public.has_permission('perform_ultrasound'))
          or (coalesce(new.details ->> 'availability', 'in_house') = 'referral'
              and public.has_permission('create_clinical_plan'))) then
    raise exception 'A critical finding is marked or cleared by imaging staff, with the report.'
      using errcode = '42501';
  end if;
  return new;
end;
$function$;
