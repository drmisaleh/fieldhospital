-- Migration: 20261009100000_critical_lab_results_close_the_loop.sql
-- Description: A critical lab value raises a critical alert, and is signed
--              off with what was done about it.
--
-- A potassium of 6.8 was flagged critical_high the moment it was saved
-- (20261005100000), and then waited like any other result. The "result
-- ready" notice that went to whoever ordered it stops at 'warning'
-- (20260908150000), which left critical alerts to "a later phase" that never
-- came. The loop is now closed the way a critical observation's is
-- (20260908170000):
--
--   - A save that holds a critical value raises one critical alert for its
--     order: to whoever ordered it, and to whoever may place orders on duty
--     now (every holder when nobody able is rostered). It blocks their screen
--     until acknowledged, and escalate_unacknowledged widens it after 15
--     minutes like any other critical alert. One alert per order per save,
--     naming every critical value in it, not one dialog per value.
--   - review_result takes what was done about it. A result whose latest entry
--     holds a critical value is refused without it; the answer is stamped
--     into the order's details as resultReviewCriticalResponse, beside who
--     reviewed it. A review of a result that is not critical carries none.
--   - Signing it off acknowledges the reviewer's own alerts for it: they have
--     done more than acknowledge. Other recipients still acknowledge their
--     own - an acknowledgement says a named clinician took it on, and is
--     never recorded for someone who did not.
--   - actions_guard_result_review now also keeps resultReviewCriticalResponse
--     to review_result.

-- ---------------------------------------------------------------------------
-- 1. Whether a lab order's latest entry holds a critical value
--
-- The latest value per component, as LabResult.latestFor reads them: a panel
-- entered one test at a time is judged on each test's latest value, and a
-- critical value entered again as normal is no longer critical.
-- ---------------------------------------------------------------------------
create or replace function public.lab_result_is_critical(p_action_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
      from (
        select distinct on (lower(r.component_code)) r.flag
          from public.lab_results r
         where r.action_id = p_action_id
         order by lower(r.component_code), r.reported_at desc, r.created_at desc
      ) latest
     where latest.flag in ('critical_low', 'critical_high')
  );
$$;

comment on function public.lab_result_is_critical(uuid) is
  'Whether the latest value of any component of a lab order is critical.';

revoke execute on function public.lab_result_is_critical(uuid) from public, anon;
grant execute on function public.lab_result_is_critical(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. A critical value raises a critical alert
--
-- Per statement, from the rows it inserted: the lab form saves an entry's
-- values in one insert, so all of them are in hand at once. A row-level
-- trigger would see them one at a time and raise a dialog for each.
-- ---------------------------------------------------------------------------
create or replace function public.notify_on_critical_lab_result()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  r record;
begin
  for r in
    select n.action_id,
           -- The entry's first critical row stands for it: the alert's
           -- source, and its dedupe key.
           (array_agg(n.id order by n.id))[1] as first_id,
           string_agg(
             n.component_name || ' ' || n.text_value
               || coalesce(' ' || nullif(btrim(n.unit), ''), '')
               || case n.flag when 'critical_low' then ' (critical low)'
                              else ' (critical high)' end,
             ' · ' order by n.component_name
           ) as summary
      from new_rows n
     where n.flag in ('critical_low', 'critical_high')
     group by n.action_id
  loop
    perform public.notify_users(
      p_recipients    => (
        select coalesce(array_agg(distinct x), '{}'::uuid[])
          from unnest(
                 public.responders_with_permission('create_clinical_plan')
                 || array[public.try_uuid(a.requested_by_id)]
               ) as x
         where x is not null
      ),
      p_category      => 'lab_critical',
      p_severity      => 'critical',
      p_title         => 'Critical result: ' || coalesce(p.name, 'a patient')
                         || ' - ' || a.title,
      p_body          => r.summary,
      p_dedupe_suffix => r.first_id::text,
      p_patient_id    => a.patient_id,
      p_encounter_id  => a.encounter_id,
      p_source_table  => 'lab_results',
      p_source_id     => r.first_id,
      p_action_route  => '/encounters/' || a.encounter_id::text || '/orders'
    )
      from public.actions a
      left join public.patients p on p.id = a.patient_id
     where a.id = r.action_id;
  end loop;
  return null;
end;
$$;

comment on function public.notify_on_critical_lab_result() is
  'Raises one critical alert per lab order for the critical values an insert '
  'into lab_results holds.';

revoke execute on function public.notify_on_critical_lab_result() from public, anon;

drop trigger if exists lab_results_notify_critical on public.lab_results;
create trigger lab_results_notify_critical
  after insert on public.lab_results
  referencing new table as new_rows
  for each statement
  execute function public.notify_on_critical_lab_result();

-- ---------------------------------------------------------------------------
-- 3. Signing a result off, with what was done about a critical one
--
-- Replaces review_result(uuid). Called with the action id alone, as before,
-- it still signs off a result that is not critical.
-- ---------------------------------------------------------------------------
drop function if exists public.review_result(uuid);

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

  v_critical := v_action.category = 'laboratory'
                and public.lab_result_is_critical(v_action.id);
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
     and source_table = 'lab_results'
     and source_id in (select id from public.lab_results where action_id = v_action.id);
end;
$$;

comment on function public.review_result(uuid, text) is
  'Signs off a laboratory or imaging result: who reviewed it, when, and which '
  'result it was; for a critical one, what was done about it. For whoever may '
  'place orders.';

revoke execute on function public.review_result(uuid, text) from public, anon;
grant execute on function public.review_result(uuid, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. Nothing else writes a review - nor what was done about it
--
-- As 20261004100000, with resultReviewCriticalResponse among the keys.
-- ---------------------------------------------------------------------------
create or replace function public.guard_result_review()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_key text;
  v_new jsonb;
  v_old jsonb;
begin
  -- Migrations and the service role.
  if auth.uid() is null then
    return new;
  end if;
  if coalesce(current_setting('app.reviewing_result', true), '') = new.id::text then
    return new;
  end if;

  foreach v_key in array array[
    'resultReviewedAt', 'resultReviewedById', 'resultReviewedBy',
    'resultReviewedFor', 'resultReviewBackfilled', 'resultReviewCriticalResponse'
  ] loop
    v_new := new.details -> v_key;
    continue when v_new is null or v_new = 'null'::jsonb;
    v_old := case when tg_op = 'UPDATE' then old.details -> v_key end;
    if v_old is null or v_old = 'null'::jsonb then
      raise exception 'A result is signed off through review_result, not by writing its review.'
        using errcode = '42501';
    end if;
    if v_key in ('resultReviewedAt', 'resultReviewedFor') then
      continue when date_trunc('milliseconds', (v_new #>> '{}')::timestamptz)
                  = date_trunc('milliseconds', (v_old #>> '{}')::timestamptz);
    else
      continue when v_new = v_old;
    end if;
    raise exception 'A result is signed off through review_result, not by writing its review.'
      using errcode = '42501';
  end loop;
  return new;
end;
$$;

comment on function public.guard_result_review() is
  'Refuses a result review, or what was done about a critical one, set or '
  'changed anywhere but review_result.';
