-- Migration: 20261104100000_plans_close_and_change_safely.sql
-- Description: A held order's replacement stays held; a plan closes only
--              when nothing in it is open; staged medication changes are
--              committed all together or not at all.
--
--   - replace_order: modifying a held standing order wrote its replacement
--     in force at once, and a care order's replacement then stopped the
--     order of its kind still in force - a post-op diet changed while the
--     patient was in theatre ended the nil by mouth. The replacement of a
--     held order is held, until the same thing, and starts as it would have.
--   - plans_guard_close: a plan was refused completion or cancellation only
--     by the app, from what it had loaded; an order added meanwhile, or a
--     second device, left a closed plan with open orders, which the Pending
--     view then hid. The server now asks the same question the app does
--     (isActionOpen, clinical_action_step.dart): held, a result not yet
--     read, or a status that is not finished.
--   - commit_medication_changes: the medication workspace made its plan
--     empty, then sent each change on its own; a refusal or a dropped
--     connection part-way left an empty or half-applied plan. Now the plan
--     and every change are one transaction. Adjustments go through
--     modify_medication_order_atomic as before (their effective time, the
--     infusion's settling); the rest through add_to_clinical_plan.

-- ---------------------------------------------------------------------------
-- 1. A held order's replacement is held
--
-- As 20261013100000, with the hold carried over.
-- ---------------------------------------------------------------------------
create or replace function public.replace_order(
  p_action_id   uuid,
  p_reason      text,
  p_replacement jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_old  public.actions;
  v_new  uuid := gen_random_uuid();
  v_repl jsonb := coalesce(p_replacement, '{}'::jsonb);
begin
  -- Read before it is discontinued: whether it was held is gone after.
  select * into v_old from public.actions where id = p_action_id;

  -- The same refusals as discontinuing it: signed in, may place orders, a
  -- reason, an order still open.
  perform public.discontinue_order(p_action_id, p_reason);

  if v_old.category::text not in ('nursingInstruction', 'monitoring') then
    raise exception 'Only a standing order is modified; repeat any other.'
      using errcode = '22023';
  end if;

  -- Held until the same thing, starting as the replacement would have.
  if lower(v_old.status) = 'held' and lower(coalesce(v_repl ->> 'status', '')) <> 'held' then
    v_repl := v_repl || jsonb_build_object(
      'status',  'held',
      'details', coalesce(v_repl -> 'details', '{}'::jsonb) || jsonb_build_object(
        'releaseStatus', coalesce(
          nullif(v_repl ->> 'status', ''),
          v_old.details ->> 'releaseStatus',
          'requested'),
        'holdUntil', v_old.details ->> 'holdUntil'));
  end if;

  insert into public.actions
  select * from jsonb_populate_record(
    null::public.actions,
    v_repl || jsonb_build_object(
      'id',              v_new,
      'plan_id',         v_old.plan_id,
      'patient_id',      v_old.patient_id,
      'encounter_id',    v_old.encounter_id,
      'category',        v_old.category,
      'requested_by_id', auth.uid()::text,
      'details',         coalesce(v_repl -> 'details', '{}'::jsonb)
                           || jsonb_build_object('replacesId', v_old.id),
      'created_at',      now(),
      'updated_at',      now(),
      'acknowledged_at', null,
      'acknowledged_by', null,
      'acknowledged_by_name', null
    )
  );

  update public.actions
     set details = coalesce(details, '{}'::jsonb) || jsonb_build_object('replacedById', v_new)
   where id = v_old.id;
  return v_new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 2. A plan closes only when nothing in it is open
-- ---------------------------------------------------------------------------

-- Whether an order is still open, as the app's isActionOpen says: cancelled
-- is closed; held is open; a lab or imaging result is open until it is read
-- (resultReviewedFor is the result it was read for); otherwise a finished
-- status closes it.
create or replace function public.action_is_open(a public.actions)
returns boolean
language sql
immutable
set search_path = public
as $$
  select case
    when lower(a.status) = 'cancelled' then false
    when lower(a.status) = 'held' then true
    when a.category::text in ('laboratory', 'radiology') then
      case
        when lower(a.status) in ('completed', 'reported')
             or nullif(a.details ->> 'completedAt', '') is not null then
          case
            when nullif(a.details ->> 'resultReviewedAt', '') is null then true
            when nullif(a.details ->> 'completedAt', '') is null then false
            when nullif(a.details ->> 'resultReviewedFor', '') is null then true
            else (a.details ->> 'resultReviewedFor')::timestamptz
                   <> (a.details ->> 'completedAt')::timestamptz
          end
        else lower(a.status) <> 'discontinued'
      end
    else lower(a.status) not in (
      'completed', 'reviewed', 'discontinued', 'executed', 'seen',
      'performed', 'reported')
  end
$$;

comment on function public.action_is_open(public.actions) is
  'Whether an order is still open, as the app''s isActionOpen says.';

-- The orders and medications of a plan still open. Definer: whoever closes
-- the plan is told of every open order, not only those they may read.
create or replace function public.plan_open_orders(p_plan_id uuid)
returns text[]
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(array_agg(title order by title), '{}')
    from (
      select a.title from public.actions a
       where a.plan_id = p_plan_id and public.action_is_open(a)
      union all
      select m.medication_name from public.medication_orders m
       where m.plan_id = p_plan_id
         and lower(m.status::text) not in ('completed', 'discontinued', 'cancelled')
    ) open_orders
$$;

comment on function public.plan_open_orders(uuid) is
  'The titles of a plan''s orders and medications still open.';

revoke execute on function public.plan_open_orders(uuid) from public, anon;
grant execute on function public.plan_open_orders(uuid) to authenticated, service_role;

create or replace function public.guard_plan_close()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_open text[];
begin
  if new.status::text in ('completed', 'cancelled')
     and old.status::text in ('active', 'draft') then
    v_open := public.plan_open_orders(new.id);
    if cardinality(v_open) > 0 then
      raise exception '% still open: %. Finish or cancel % first.',
        case when cardinality(v_open) = 1 then '1 order is'
             else cardinality(v_open) || ' orders are' end,
        array_to_string(v_open[1:3], ', ')
          || case when cardinality(v_open) > 3
                  then ' and ' || (cardinality(v_open) - 3) || ' more' else '' end,
        case when cardinality(v_open) = 1 then 'it' else 'them' end
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists plans_guard_close on public.plans;
create trigger plans_guard_close
  before update of status on public.plans
  for each row execute function public.guard_plan_close();

-- ---------------------------------------------------------------------------
-- 3. Staged medication changes, all together or not at all
--
-- p_plan as create_clinical_plan takes it. p_changes in the order staged:
-- each an add_to_clinical_plan medication op (start, hold, resume, stop),
-- or an adjustment - kind 'adjust_at', with target_order_id, order,
-- occurrences, effective_at, reason, changes and clinician_name - which
-- goes through modify_medication_order_atomic.
-- ---------------------------------------------------------------------------
create or replace function public.commit_medication_changes(
  p_plan    jsonb,
  p_changes jsonb
)
returns uuid
language plpgsql
set search_path = public
as $$
declare
  v_plan_id uuid;
  v_change  jsonb;
begin
  if auth.uid() is null then
    raise exception 'Committing medication changes requires a signed-in user.'
      using errcode = '42501';
  end if;
  if jsonb_typeof(p_changes) is distinct from 'array'
     or jsonb_array_length(p_changes) = 0 then
    raise exception 'There are no medication changes to commit.' using errcode = '22023';
  end if;

  v_plan_id := public.create_clinical_plan(p_plan, '[]'::jsonb, '[]'::jsonb);

  for v_change in select * from jsonb_array_elements(p_changes)
  loop
    if v_change ->> 'kind' = 'adjust_at' then
      perform public.modify_medication_order_atomic(
        nullif(v_change ->> 'target_order_id', '')::uuid,
        coalesce(v_change -> 'order', '{}'::jsonb) || jsonb_build_object('plan_id', v_plan_id),
        coalesce(nullif(v_change ->> 'effective_at', '')::timestamptz, now()),
        coalesce(nullif(v_change ->> 'reason', ''), 'Regimen adjusted via clinical plan'),
        coalesce(nullif(v_change ->> 'clinician_name', ''), 'Clinician'),
        v_change -> 'changes',
        coalesce(v_change -> 'occurrences', '[]'::jsonb),
        auth.uid()::text
      );
    else
      perform public.add_to_clinical_plan(v_plan_id, '[]'::jsonb, jsonb_build_array(v_change));
    end if;
  end loop;

  return v_plan_id;
end;
$$;

comment on function public.commit_medication_changes(jsonb, jsonb) is
  'Makes a plan and applies every staged medication change to it, in one '
  'transaction, as the calling user. Returns the plan''s id.';

revoke execute on function public.commit_medication_changes(jsonb, jsonb) from public, anon;
grant execute on function public.commit_medication_changes(jsonb, jsonb) to authenticated, service_role;

do $$
begin
  if to_regprocedure('public.commit_medication_changes(jsonb, jsonb)') is null
     or to_regprocedure('public.plan_open_orders(uuid)') is null then
    raise exception 'commit_medication_changes or plan_open_orders is missing after migration';
  end if;
end $$;
