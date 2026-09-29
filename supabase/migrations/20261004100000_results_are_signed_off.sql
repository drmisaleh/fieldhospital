-- Migration: 20261004100000_results_are_signed_off.sql
-- Description: A clinician signs off a laboratory or imaging result.
--
-- A result was done the moment the laboratory or radiology entered it.
-- Nothing recorded that anyone who ordered it had read it, so a potassium of
-- 6.8 entered at 03:00 looked the same at 09:00 whether or not the ward round
-- had seen it. A result is now signed off by a clinician, and until it is,
-- the order is still something to do.
--
--   - review_result stamps who reviewed a result and when into the order's
--     details, beside the result: resultReviewedAt, resultReviewedById,
--     resultReviewedBy. It also records which result it was -
--     resultReviewedFor, a copy of the result's completedAt - so a result
--     entered again afterwards asks to be reviewed again. Comparing the two
--     times would not do: completedAt comes from the device that entered the
--     result, and one a few minutes fast would put a review "before" the
--     result it reviewed.
--   - Whoever may place orders may review what comes back
--     (create_clinical_plan).
--   - Nothing else writes a review. actions_guard_result_review refuses one
--     set or changed anywhere but review_result, as
--     actions_guard_disposition_status keeps a discharge to its function.
--     Removing one is allowed: the lab and imaging forms save a new result
--     without the old review, which is what asks for a new one.
--   - Results entered before this are not asked about. They are marked with
--     the time of this migration and resultReviewBackfilled, and no reviewer,
--     so nobody is recorded as having read what nobody was asked to. A result
--     entered again after today is asked about like any other.

-- ---------------------------------------------------------------------------
-- 1. Results already entered
--
-- Only on the first run: once review_result exists, a result without a
-- review is one entered since, and is waiting for a clinician.
--
-- Without actions_touch_updated_at: marking a result is not a change to the
-- order, and the Completed list runs most recently changed first, so every
-- old result would otherwise have jumped to the top of it.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname = 'review_result'
  ) then
    alter table public.actions disable trigger actions_touch_updated_at;
    update public.actions
       set details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
             'resultReviewedAt', date_trunc('milliseconds', now()),
             'resultReviewedFor', details -> 'completedAt',
             'resultReviewBackfilled', true
           )
     where category in ('laboratory', 'radiology')
       and (status in ('completed', 'reported')
            or coalesce(details, '{}'::jsonb) ? 'completedAt')
       and (details ->> 'resultReviewedAt') is null;
    alter table public.actions enable trigger actions_touch_updated_at;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. Signing a result off
-- ---------------------------------------------------------------------------
create or replace function public.review_result(p_action_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action  public.actions;
  v_details jsonb;
  v_name    text;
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

  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.reviewing_result', v_action.id::text, true);
  update public.actions
     set details = (v_details - 'resultReviewBackfilled') || jsonb_build_object(
           'resultReviewedAt', date_trunc('milliseconds', now()),
           'resultReviewedById', auth.uid(),
           'resultReviewedBy', coalesce(v_name, 'Staff'),
           'resultReviewedFor', v_details -> 'completedAt'
         ),
         updated_at = now()
   where id = v_action.id;
  perform set_config('app.reviewing_result', '', true);
end;
$$;

comment on function public.review_result(uuid) is
  'Signs off a laboratory or imaging result: who reviewed it, when, and which '
  'result it was. For whoever may place orders.';

revoke execute on function public.review_result(uuid) from public, anon;
grant execute on function public.review_result(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Nothing else writes a review
--
-- Compared as timestamps where they are times, to the millisecond a web
-- client holds, so one that echoes a review back unchanged in another
-- spelling is not refused. Reviews are stamped to the millisecond for the
-- same reason.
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
    'resultReviewedFor', 'resultReviewBackfilled'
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
  'Refuses a result review set or changed anywhere but review_result.';

drop trigger if exists actions_guard_result_review on public.actions;
create trigger actions_guard_result_review
  before insert or update of details on public.actions
  for each row execute function public.guard_result_review();
