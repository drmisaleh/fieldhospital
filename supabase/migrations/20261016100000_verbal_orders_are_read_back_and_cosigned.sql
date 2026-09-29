-- Migration: 20261016100000_verbal_orders_are_read_back_and_cosigned.sql
-- Description: A nurse enters an order a doctor gave by voice or telephone,
--              read back; the doctor cosigns it.
--
-- In the ER or a mass-casualty event the doctor is at another bed with
-- gloved hands: "Neuro obs every fifteen minutes, and a chest X-ray." There
-- was no way to write that down as an order - only a note, or waiting for
-- the doctor to find a tablet - and nothing asked the doctor afterwards to
-- confirm it was what they said.
--
--   - enter_verbal_order: whoever carries out nursing care enters the order
--     in the name of the doctor who gave it (someone who may place orders),
--     verbal or telephone, only once it has been read back. It goes into the
--     encounter's "Verbal and telephone orders" plan, made when first
--     needed, and the doctor is notified to cosign it. Orders placed this
--     way are those the ward carries out or requests - not medication,
--     surgery or disposition.
--   - cosign_order: whoever may place orders confirms it; stamped
--     cosignedAt/By/ById. The order is carried out meanwhile - cosigning
--     attests it, it does not release it.
--   - The order's details say how it came: orderMode, readBack, enteredBy.
--     Only these functions write those or the cosign.
--   - Forms that save an order whole (the lab and imaging record pages)
--     rewrite its details from what they know, which would drop every key
--     the server wrote - the verbal order and its cosign, a discontinue
--     reason, a hold, a release. Those keys are now kept when an update
--     leaves them out.
--   - action_events records the cosign, and notes on a verbal order's
--     "ordered" event whose order it was.

-- ---------------------------------------------------------------------------
-- 1. Server-written details survive a whole-order save
-- ---------------------------------------------------------------------------
create or replace function public.keep_order_details()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_key text;
begin
  foreach v_key in array array[
    'orderMode', 'readBack', 'enteredBy', 'enteredById',
    'cosignedAt', 'cosignedBy', 'cosignedById',
    'discontinueReason', 'discontinuedAt', 'discontinuedBy', 'discontinuedById',
    'replacesId', 'replacedById',
    'releaseStatus', 'holdUntil', 'releasedAt', 'releasedBy', 'releasedById',
    'dueFrom'
  ] loop
    if coalesce(old.details, '{}'::jsonb) ? v_key
       and not coalesce(new.details, '{}'::jsonb) ? v_key then
      new.details := coalesce(new.details, '{}'::jsonb)
                     || jsonb_build_object(v_key, old.details -> v_key);
    end if;
  end loop;
  return new;
end;
$$;

comment on function public.keep_order_details() is
  'Keeps the details keys the server writes when an update leaves them out.';

drop trigger if exists actions_keep_order_details on public.actions;
create trigger actions_keep_order_details
  before update of details on public.actions
  for each row execute function public.keep_order_details();

-- ---------------------------------------------------------------------------
-- 2. Only enter_verbal_order and cosign_order write how an order came
-- ---------------------------------------------------------------------------
create or replace function public.guard_verbal_order()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_key text;
  v_new jsonb;
  v_old jsonb;
begin
  if auth.uid() is null then
    return new;
  end if;
  if coalesce(current_setting('app.verbal_order', true), '') = 'on' then
    return new;
  end if;
  foreach v_key in array array[
    'orderMode', 'readBack', 'enteredBy', 'enteredById',
    'cosignedAt', 'cosignedBy', 'cosignedById'
  ] loop
    v_new := new.details -> v_key;
    -- Left out is kept (keep_order_details), not removed.
    continue when v_new is null;
    v_old := case when tg_op = 'UPDATE' then old.details -> v_key end;
    continue when v_old is not null and v_new = v_old;
    raise exception 'A verbal order is entered and cosigned through its functions, not by writing it.'
      using errcode = '42501';
  end loop;
  return new;
end;
$$;

comment on function public.guard_verbal_order() is
  'Refuses a verbal order''s mode, read-back, enterer or cosign written '
  'anywhere but enter_verbal_order and cosign_order.';

drop trigger if exists actions_guard_verbal_order on public.actions;
create trigger actions_guard_verbal_order
  before insert or update of details on public.actions
  for each row execute function public.guard_verbal_order();

-- ---------------------------------------------------------------------------
-- 3. Entering one
-- ---------------------------------------------------------------------------
create or replace function public.enter_verbal_order(
  p_encounter_id uuid,
  p_order        jsonb,
  p_mode         text,
  p_ordered_by   uuid,
  p_read_back    boolean
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_encounter public.encounters;
  v_plan_id   uuid;
  v_id        uuid := gen_random_uuid();
  v_category  text := p_order ->> 'category';
  v_nurse     text;
  v_patient   text;
begin
  if auth.uid() is null then
    raise exception 'Sign in to enter an order.' using errcode = '42501';
  end if;
  if not public.has_permission('nursing_care_plans') then
    raise exception 'Verbal and telephone orders are entered by whoever carries out nursing care.'
      using errcode = '42501';
  end if;
  if p_mode is null or p_mode not in ('verbal', 'telephone') then
    raise exception 'An order given by voice is verbal or telephone.' using errcode = '22023';
  end if;
  if p_read_back is not true then
    raise exception 'A verbal or telephone order is entered only once it has been read back.'
      using errcode = 'P0001';
  end if;
  if p_ordered_by is null
     or not (p_ordered_by = any (public.users_with_permission('create_clinical_plan'))) then
    raise exception 'Name the doctor who gave the order: someone who may place orders.'
      using errcode = '22023';
  end if;
  if v_category is null or v_category not in (
    'laboratory', 'radiology', 'procedure', 'bedsideIntervention',
    'consultation', 'monitoring', 'nursingInstruction', 'followUp'
  ) then
    raise exception 'A medication, a surgery or a disposition is not taken as a verbal order here.'
      using errcode = '22023';
  end if;

  select * into v_encounter from public.encounters where id = p_encounter_id;
  if not found then
    raise exception 'That encounter no longer exists.' using errcode = 'P0002';
  end if;

  select name into v_nurse from public.profiles where id = auth.uid();

  -- The encounter's plan for them, made when first needed.
  select id into v_plan_id from public.plans
   where encounter_id = v_encounter.id
     and title = 'Verbal and telephone orders'
     and status::text in ('active', 'draft')
   order by created_at desc
   limit 1;
  if v_plan_id is null then
    insert into public.plans
      (patient_id, encounter_id, title, plan_type, summary, created_by_id, status)
    values
      (v_encounter.patient_id, v_encounter.id, 'Verbal and telephone orders', 'custom',
       'Orders given by voice or telephone, entered by nursing and cosigned by the doctor.',
       auth.uid()::text, 'active')
    returning id into v_plan_id;
  end if;

  perform set_config('app.verbal_order', 'on', true);
  insert into public.actions
  select * from jsonb_populate_record(
    null::public.actions,
    p_order || jsonb_build_object(
      'id',              v_id,
      'plan_id',         v_plan_id,
      'patient_id',      v_encounter.patient_id,
      'encounter_id',    v_encounter.id,
      'requested_by_id', p_ordered_by::text,
      -- Its cosign is the doctor's to give, never the order's to carry in.
      'details',         (coalesce(p_order -> 'details', '{}'::jsonb)
                            - 'cosignedAt' - 'cosignedBy' - 'cosignedById')
                         || jsonb_build_object(
                           'orderMode',   p_mode,
                           'readBack',    true,
                           'enteredBy',   coalesce(v_nurse, 'Staff'),
                           'enteredById', auth.uid()
                         ),
      'created_at',      now(),
      'updated_at',      now()
    )
  );
  perform set_config('app.verbal_order', '', true);

  select name into v_patient from public.patients where id = v_encounter.patient_id;
  perform public.notify_users(
    p_recipients    => array[p_ordered_by],
    p_category      => 'verbal_order',
    p_severity      => 'warning',
    p_title         => 'Cosign your ' || p_mode || ' order: ' || coalesce(v_patient, 'a patient'),
    p_body          => coalesce(p_order ->> 'title', 'An order') || ', entered by '
                       || coalesce(v_nurse, 'nursing') || '.',
    p_dedupe_suffix => v_id::text,
    p_patient_id    => v_encounter.patient_id,
    p_encounter_id  => v_encounter.id,
    p_source_table  => 'actions',
    p_source_id     => v_id,
    p_action_route  => '/encounters/' || v_encounter.id::text || '/orders'
  );
  return v_id;
end;
$$;

comment on function public.enter_verbal_order(uuid, jsonb, text, uuid, boolean) is
  'Enters an order given by voice or telephone, read back, in the name of the '
  'doctor who gave it, and asks that doctor to cosign it.';

revoke execute on function public.enter_verbal_order(uuid, jsonb, text, uuid, boolean) from public, anon;
grant execute on function public.enter_verbal_order(uuid, jsonb, text, uuid, boolean) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. Cosigning one
-- ---------------------------------------------------------------------------
create or replace function public.cosign_order(p_action_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action public.actions;
  v_name   text;
begin
  if auth.uid() is null then
    raise exception 'Sign in to cosign an order.' using errcode = '42501';
  end if;
  if not public.has_permission('create_clinical_plan') then
    raise exception 'Cosigning an order is for whoever may place orders.' using errcode = '42501';
  end if;
  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That order no longer exists.' using errcode = 'P0002';
  end if;
  if (v_action.details ->> 'orderMode') is null then
    raise exception 'Only a verbal or telephone order is cosigned.' using errcode = '22023';
  end if;
  -- The first cosign stands.
  if (v_action.details ->> 'cosignedAt') is not null then
    return;
  end if;

  select name into v_name from public.profiles where id = auth.uid();
  perform set_config('app.verbal_order', 'on', true);
  update public.actions
     set details = v_action.details || jsonb_build_object(
           'cosignedAt', date_trunc('milliseconds', now()),
           'cosignedBy', coalesce(v_name, 'Staff'),
           'cosignedById', auth.uid()
         )
   where id = v_action.id;
  perform set_config('app.verbal_order', '', true);

  -- The request to cosign it is answered.
  update public.notifications
     set read_at = coalesce(read_at, now())
   where recipient_id = auth.uid()
     and category = 'verbal_order'
     and source_id = v_action.id;
end;
$$;

comment on function public.cosign_order(uuid) is
  'Cosigns a verbal or telephone order, for whoever may place orders.';

revoke execute on function public.cosign_order(uuid) from public, anon;
grant execute on function public.cosign_order(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 5. The history records the cosign, and whose a verbal order was
-- ---------------------------------------------------------------------------
alter table public.action_events drop constraint if exists action_events_kind_check;
alter table public.action_events add constraint action_events_kind_check
  check (kind in ('ordered', 'status', 'acknowledged', 'reviewed', 'cosigned'));

create or replace function public.record_action_event()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_by     uuid := auth.uid();
  v_name   text;
  v_doctor text;
begin
  if v_by is not null then
    select name into v_name from public.profiles where id = v_by;
  end if;

  if tg_op = 'INSERT' then
    v_by := coalesce(v_by, public.try_uuid(new.requested_by_id));
    if v_name is null and v_by is not null then
      select name into v_name from public.profiles where id = v_by;
    end if;
    if (new.details ->> 'orderMode') is not null then
      select name into v_doctor from public.profiles
       where id = public.try_uuid(new.requested_by_id);
    end if;
    insert into public.action_events (action_id, encounter_id, kind, to_status, by, by_name, note)
    values (new.id, new.encounter_id, 'ordered', new.status, v_by, v_name,
            case when (new.details ->> 'orderMode') is not null
                 then initcap(new.details ->> 'orderMode') || ' order from '
                      || coalesce(v_doctor, 'the doctor') || ', read back'
            end);
    return null;
  end if;

  if lower(new.status) is distinct from lower(old.status) then
    insert into public.action_events
      (action_id, encounter_id, kind, from_status, to_status, by, by_name, note)
    values
      (new.id, new.encounter_id, 'status', old.status, new.status, v_by, v_name,
       nullif(btrim(coalesce(current_setting('app.status_reason', true), '')), ''));
  end if;

  if new.acknowledged_by is not null and old.acknowledged_by is null then
    insert into public.action_events (action_id, encounter_id, at, kind, by, by_name)
    values (new.id, new.encounter_id, coalesce(new.acknowledged_at, now()), 'acknowledged',
            new.acknowledged_by, new.acknowledged_by_name);
  end if;

  if (new.details ->> 'resultReviewedAt') is not null
     and (new.details -> 'resultReviewedAt') is distinct from (old.details -> 'resultReviewedAt')
     and (new.details ->> 'resultReviewedById') is not null then
    insert into public.action_events (action_id, encounter_id, kind, by, by_name, note)
    values (new.id, new.encounter_id, 'reviewed',
            public.try_uuid(new.details ->> 'resultReviewedById'),
            new.details ->> 'resultReviewedBy',
            new.details ->> 'resultReviewCriticalResponse');
  end if;

  if (new.details ->> 'cosignedAt') is not null
     and (old.details ->> 'cosignedAt') is null then
    insert into public.action_events (action_id, encounter_id, kind, by, by_name)
    values (new.id, new.encounter_id, 'cosigned',
            public.try_uuid(new.details ->> 'cosignedById'), new.details ->> 'cosignedBy');
  end if;
  return null;
end;
$$;

comment on function public.record_action_event() is
  'Records each event on an order in action_events.';

revoke execute on function public.record_action_event() from public, anon;
