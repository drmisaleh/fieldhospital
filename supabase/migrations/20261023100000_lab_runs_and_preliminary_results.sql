-- Migration: 20261023100000_lab_runs_and_preliminary_results.sql
-- Description: The bench may record when a run starts, and a value may be
--              preliminary.
--
-- A specimen on the bench read "On the bench" from the moment it arrived
-- until its result was in, whether it was waiting for a batch or halfway
-- through the analyser, so the ward rang to ask. And every value saved was
-- final: a culture read at 24 hours, before identification, could only be
-- withheld or presented as settled.
--
--   - start_lab_run stamps processingStartedAt/By/ById on a received
--     specimen. It changes no status, so nothing that reads the specimen's
--     stage is affected, and it is optional: a bench that never taps it never
--     shows it. A run stamped before the specimen was last received belongs
--     to a specimen since rejected and redrawn, and a new run may start over
--     it.
--   - lab_results.status is 'final' or 'preliminary'. The order keeps the
--     preliminary tests in details.preliminaryTests and is not completed
--     while any remains, so review_result, which signs off completed
--     results only, cannot sign off a preliminary one. A critical value
--     raises its alert whether preliminary or not
--     (lab_results_notify_critical).

-- A timestamp from details text, or null when it is not one.
create or replace function public.try_timestamptz(p text)
returns timestamptz language plpgsql stable as $$
begin
  return p::timestamptz;
exception when others then
  return null;
end $$;

create or replace function public.start_lab_run(p_action_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action   public.actions;
  v_name     text;
  v_now      timestamptz := now();
  v_started  timestamptz;
  v_received timestamptz;
begin
  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That request no longer exists.' using errcode = 'P0002';
  end if;
  if v_action.category <> 'laboratory' then
    raise exception 'Only a laboratory request has a specimen to run.' using errcode = '22023';
  end if;
  if not public.has_permission('enter_lab_results') then
    raise exception 'Starting a run is the laboratory''s to record.' using errcode = '42501';
  end if;
  if v_action.status in ('completed', 'reported') then
    raise exception 'That request is already resulted.' using errcode = 'P0001';
  end if;
  if v_action.status <> 'received' then
    raise exception 'A specimen is run once it is received on the bench.' using errcode = 'P0001';
  end if;

  v_started  := public.try_timestamptz(v_action.details ->> 'processingStartedAt');
  v_received := public.try_timestamptz(v_action.details ->> 'receivedAt');
  if v_started is not null and (v_received is null or v_started >= v_received) then
    raise exception 'That specimen is already running.' using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  update public.actions
     set updated_at = v_now,
         details    = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'processingStartedAt', v_now,
           'processingStartedBy', coalesce(v_name, 'Staff'),
           'processingStartedById', auth.uid()
         )
   where id = v_action.id;
end;
$$;

comment on function public.start_lab_run(uuid) is
  'Stamps when the bench started running a received specimen. Optional, and changes no status.';

revoke execute on function public.start_lab_run(uuid) from public, anon;
grant execute on function public.start_lab_run(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- A value is final or preliminary.
-- Not validated against old rows: they are all 'final', the column default,
-- but a constraint that fails on a hosted database would block the deploy.
-- ---------------------------------------------------------------------------
alter table public.lab_results drop constraint if exists lab_results_status_check;
alter table public.lab_results
  add constraint lab_results_status_check check (status in ('final', 'preliminary')) not valid;
