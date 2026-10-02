-- Migration: 20261103100000_orders_placed_outside_a_plan.sql
-- Description: An order can be placed on its own, outside any plan.
--
-- Every order belonged to a plan, so one potassium or one chest X-ray meant
-- the plan form - a plan type, a title, a narrative - or finding a plan to
-- add it to. The ward worked round it: an ER STAT plan per preset, a
-- "Verbal and telephone orders" plan found by its title, a "Medication &
-- Clinical Management Plan" made up when a drug was prescribed with no plan
-- open.
--
-- An order still needs a row in plans (actions.plan_id and
-- medication_orders.plan_id are not null, and the policies, the plan
-- functions and the order history all hang off it), so the encounter keeps
-- one list of orders placed outside a plan: a plans row of kind 'orders'.
-- The app shows it as "Orders outside a plan", not as a plan.
--
--   - plans.kind: 'plan' (every existing row) or 'orders'. At most one
--     'orders' row per encounter. A row's kind never changes, and the list
--     is never completed, cancelled or renamed - it is not a plan to finish,
--     and add_to_clinical_plan only adds to an open one.
--   - encounter_order_list(encounter): the list, made when first needed.
--     Internal: the server's own functions call it. order_list_for_encounter
--     is the same for a signed-in prescriber, so a drug prescribed with no
--     plan goes on the list rather than into whichever plan was open, and a
--     prescriber who may not write plans (an anaesthetist) can still start
--     the encounter's list.
--   - place_orders(encounter, actions, medication ops): the list, then
--     exactly what add_to_clinical_plan does - one transaction, as the
--     calling user, so the policies on actions and medication_orders decide
--     who may place what, as they do for a plan.
--   - The server's own stray plans move to the list: verbal and telephone
--     orders (found by title in a plan of their own), outside lab results
--     (an "Outside results" plan), and the retrospective crossmatch after an
--     emergency release (the patient's newest active plan on any encounter,
--     or none). Plans already made that way stay as they are.

-- ---------------------------------------------------------------------------
-- 1. What a plans row is
-- ---------------------------------------------------------------------------
alter table public.plans
  add column if not exists kind text not null default 'plan';

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'plans_kind_check'
       and conrelid = 'public.plans'::regclass
  ) then
    alter table public.plans
      add constraint plans_kind_check check (kind in ('plan', 'orders'));
  end if;
end $$;

comment on column public.plans.kind is
  '''plan'' for a clinical plan; ''orders'' for the encounter''s one list of '
  'orders placed outside any plan (place_orders).';

-- create_clinical_plan, merges and seeds insert through
-- jsonb_populate_record, which leaves a key the row does not carry null
-- rather than defaulted - and no client sends kind. A plans row is a plan
-- unless it says otherwise.
create or replace function public.plans_default_kind()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.kind := coalesce(new.kind, 'plan');
  return new;
end;
$$;

drop trigger if exists plans_default_kind on public.plans;
create trigger plans_default_kind
  before insert on public.plans
  for each row execute function public.plans_default_kind();

create unique index if not exists plans_one_order_list_per_encounter
  on public.plans (encounter_id)
  where kind = 'orders';

-- ---------------------------------------------------------------------------
-- 2. The list stays a list
-- ---------------------------------------------------------------------------
create or replace function public.guard_order_list()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.kind is distinct from old.kind then
    raise exception 'A plan does not become a list of orders, nor a list a plan.'
      using errcode = '42501';
  end if;
  if old.kind = 'orders' then
    if new.status is distinct from old.status then
      raise exception 'Orders placed outside a plan are not completed or cancelled as a plan is; '
                      'each order is finished or discontinued on its own.'
        using errcode = 'P0001';
    end if;
    if new.title is distinct from old.title then
      raise exception 'The list of orders placed outside a plan keeps its name.'
        using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists plans_guard_order_list on public.plans;
create trigger plans_guard_order_list
  before update on public.plans
  for each row execute function public.guard_order_list();

-- ---------------------------------------------------------------------------
-- 3. The encounter's list
-- ---------------------------------------------------------------------------
create or replace function public.encounter_order_list(p_encounter_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient_id uuid;
  v_list_id    uuid;
begin
  select id into v_list_id
    from public.plans
   where encounter_id = p_encounter_id
     and kind = 'orders';
  if v_list_id is not null then
    return v_list_id;
  end if;

  select patient_id into v_patient_id
    from public.encounters
   where id = p_encounter_id;
  if not found then
    raise exception 'That encounter no longer exists.' using errcode = 'P0002';
  end if;

  -- Two first orders at once both end up in the one list.
  insert into public.plans
    (patient_id, encounter_id, title, plan_type, summary, created_by_id, status, kind)
  values
    (v_patient_id, p_encounter_id, 'Orders outside a plan', 'custom', null,
     auth.uid()::text, 'active', 'orders')
  on conflict (encounter_id) where kind = 'orders' do nothing
  returning id into v_list_id;

  if v_list_id is null then
    select id into v_list_id
      from public.plans
     where encounter_id = p_encounter_id
       and kind = 'orders';
  end if;
  return v_list_id;
end;
$$;

comment on function public.encounter_order_list(uuid) is
  'The encounter''s list of orders placed outside any plan, made when first '
  'needed. Internal: for the server''s own functions.';

revoke execute on function public.encounter_order_list(uuid) from public, anon, authenticated;
grant execute on function public.encounter_order_list(uuid) to service_role;

create or replace function public.order_list_for_encounter(p_encounter_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null
     or not public.has_permission('view_patient_chart')
     or not (public.has_permission('create_clinical_plan')
             or public.has_permission('prescribe_medication')) then
    raise exception 'Only someone who may place orders or prescribe can do that.'
      using errcode = '42501';
  end if;
  return public.encounter_order_list(p_encounter_id);
end;
$$;

comment on function public.order_list_for_encounter(uuid) is
  'The encounter''s list of orders placed outside any plan, made when first '
  'needed, for whoever may place orders or prescribe.';

revoke execute on function public.order_list_for_encounter(uuid) from public, anon;
grant execute on function public.order_list_for_encounter(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. Placing orders outside a plan
-- ---------------------------------------------------------------------------
create or replace function public.place_orders(
  p_encounter_id   uuid,
  p_actions        jsonb default '[]'::jsonb,
  p_medication_ops jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Placing orders requires a signed-in user.'
      using errcode = '42501';
  end if;
  return public.add_to_clinical_plan(
    public.order_list_for_encounter(p_encounter_id), p_actions, p_medication_ops);
end;
$$;

comment on function public.place_orders(uuid, jsonb, jsonb) is
  'Places actions and medication changes on an encounter outside any plan, '
  'in one transaction, as the calling user. Returns the id of the '
  'encounter''s list of such orders.';

revoke execute on function public.place_orders(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.place_orders(uuid, jsonb, jsonb) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 5. Verbal and telephone orders go on the list
--
-- As 20261016100000, except where the order goes.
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

  -- Among the encounter's orders outside a plan, which this is: it was
  -- found by its title in a plan of its own.
  v_plan_id := public.encounter_order_list(v_encounter.id);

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

-- ---------------------------------------------------------------------------
-- 6. Outside lab results go on the list
--
-- As 20261102100000, except where the order goes.
-- ---------------------------------------------------------------------------
create or replace function public.record_outside_lab_results(
  p_action  jsonb,
  p_results jsonb
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       uuid := auth.uid();
  v_patient   uuid := nullif(p_action ->> 'patient_id', '')::uuid;
  v_encounter uuid := nullif(p_action ->> 'encounter_id', '')::uuid;
  v_details   jsonb := coalesce(p_action -> 'details', '{}'::jsonb);
  v_facility  text := nullif(btrim(coalesce(v_details ->> 'externalFacility', '')), '');
  v_collected timestamptz := nullif(v_details ->> 'externalCollectedAt', '')::timestamptz;
  v_name      text;
  v_plan      uuid;
  v_id        uuid;
begin
  if not public.has_permission('create_clinical_plan') then
    raise exception 'You do not have permission to record outside lab results.'
      using errcode = '42501';
  end if;
  if v_facility is null then
    raise exception 'Name the facility that ran the tests.' using errcode = '22023';
  end if;
  if v_collected is null then
    raise exception 'Say when the specimen was collected.' using errcode = '22023';
  end if;
  if v_collected > now() + interval '5 minutes' then
    raise exception 'A specimen cannot have been collected in the future.'
      using errcode = '22023';
  end if;
  if jsonb_typeof(p_results) is distinct from 'array'
     or jsonb_array_length(p_results) = 0 then
    raise exception 'Enter at least one value.' using errcode = '22023';
  end if;
  if not exists (
    select 1 from public.encounters
     where id = v_encounter and patient_id = v_patient
  ) then
    raise exception 'Encounter % was not found for this patient.', v_encounter
      using errcode = 'P0002';
  end if;
  if exists (
    select 1 from public.patients
     where id = v_patient and date_of_birth is not null
       and v_collected::date < date_of_birth
  ) then
    raise exception 'The specimen cannot have been collected before the patient was born.'
      using errcode = '22023';
  end if;

  select name into v_name from public.profiles where id = v_uid;

  -- Among the encounter's orders outside a plan. Each is complete from the
  -- start: nothing in it is waiting on anyone.
  v_plan := public.encounter_order_list(v_encounter);

  insert into public.actions
    (patient_id, encounter_id, plan_id, requested_by_id, priority, status,
     category, title, description, details)
  values
    (v_patient, v_encounter, v_plan, v_uid::text, 'routine', 'completed',
     'laboratory',
     coalesce(nullif(btrim(p_action ->> 'title'), ''), 'Outside lab'),
     nullif(btrim(coalesce(p_action ->> 'description', '')), ''),
     v_details || jsonb_build_object(
       'isExternal',          true,
       'externalFacility',    v_facility,
       'externalCollectedAt', to_jsonb(v_collected),
       'collectedAt',         to_jsonb(v_collected),
       'completedAt',         to_jsonb(v_collected),
       'requestedBy',         coalesce(v_name, 'Clinician')
     ))
  returning id into v_id;

  insert into public.lab_results
    (action_id, patient_id, encounter_id, component_id, component_code,
     component_name, unit, numeric_value, text_value, ref_range_low,
     ref_range_high, ref_range_text, flag, status, reported_by, reported_at,
     is_external, external_facility, external_collected_at)
  select v_id, v_patient, v_encounter, r.component_id, r.component_code,
         r.component_name, r.unit, r.numeric_value, r.text_value,
         r.ref_range_low, r.ref_range_high, r.ref_range_text,
         coalesce(r.flag, 'normal'), 'final', v_uid, v_collected,
         true, v_facility, v_collected
    from jsonb_populate_recordset(null::public.lab_results, p_results) r;

  return v_id;
end;
$$;

comment on function public.record_outside_lab_results(jsonb, jsonb) is
  'Records an outside laboratory''s results for a patient: one completed, '
  'external lab order among the encounter''s orders outside a plan, and its '
  'values, together. Needs create_clinical_plan.';

-- ---------------------------------------------------------------------------
-- 7. The crossmatch after an emergency release goes on the list
--
-- As 20260916800000, except where the order goes.
-- ---------------------------------------------------------------------------
create or replace function public.emergency_release(
  p_patient_id    uuid,
  p_component     text,
  p_count         int,
  p_reason        text,
  p_authoriser_id uuid default null
)
returns setof uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_reason  text := nullif(trim(coalesce(p_reason, '')), '');
  v_unit    public.blood_units;
  v_taken   int := 0;
  v_ids     uuid[] := '{}';
  v_plan    uuid;
  v_encounter uuid;
begin
  if not public.has_permission('issue_blood') then
    raise exception 'You do not have permission to issue blood.' using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'Say why blood is being released uncrossmatched.' using errcode = '22023';
  end if;
  if coalesce(p_count, 0) < 1 then
    raise exception 'Say how many units are needed.' using errcode = '22023';
  end if;
  if not exists (select 1 from public.patients where id = p_patient_id) then
    raise exception 'Patient % was not found.', p_patient_id using errcode = 'P0002';
  end if;

  for v_unit in
    select * from public.emergency_candidates(p_component, p_patient_id)
     limit p_count
     for update
  loop
    perform public.record_blood_unit_event(
      v_unit, 'issued', 'Emergency release: ' || v_reason, p_patient_id,
      jsonb_build_object('authoriserId', p_authoriser_id, 'uncrossmatched', true));
    update public.blood_units
       set status = 'issued',
           reserved_for_patient_id = p_patient_id,
           issued_at = now(),
           released_uncrossmatched = true,
           updated_at = now()
     where id = v_unit.id;
    v_ids := v_ids || v_unit.id;
    v_taken := v_taken + 1;
  end loop;

  -- Nothing is raised when stock runs short: some blood now beats none while
  -- the argument is had. The caller is told how many came, and the blood bank
  -- is told either way.
  if v_taken > 0 then
    -- The crossmatch still has to happen; it happens behind the patient, on
    -- the encounter they are in - the latest still open, else the latest -
    -- among its orders outside a plan. It used to go into the patient's
    -- newest active plan on any encounter, and nowhere when none was open.
    select id into v_encounter
      from public.encounters
     where patient_id = p_patient_id
     order by (discharge_date_time is null) desc, "timestamp" desc
     limit 1;
    if v_encounter is not null then
      v_plan := public.encounter_order_list(v_encounter);
    end if;

    if v_plan is not null then
      -- actions has no requested_by: 20260904's rework left only
      -- requested_by_id, which defaults to the acting user.
      insert into public.actions
        (patient_id, encounter_id, plan_id,
         priority, status, category, title, description, details)
      select p_patient_id, pl.encounter_id, pl.id,
             'stat', 'requested', 'laboratory',
             'Retrospective crossmatch',
             format('%s unit(s) of %s released uncrossmatched: %s',
                    v_taken, p_component, v_reason),
             jsonb_build_object(
               'tests', jsonb_build_array('Crossmatch', 'Group and screen'),
               'bloodUnitIds', to_jsonb(v_ids),
               'emergencyRelease', true)
        from public.plans pl where pl.id = v_plan;
    end if;
  end if;

  perform public.notify_users(
    p_recipients    => public.users_with_permission('manage_blood_bank'),
    p_category      => 'blood_emergency',
    p_severity      => 'critical',
    p_title         => case when v_taken > 0
                            then 'Uncrossmatched blood released'
                            else 'Emergency release found no stock' end,
    p_body          => case when v_taken > 0
                            then format('%s of %s requested unit(s) of %s went out uncrossmatched: %s. Crossmatch retrospectively.',
                                        v_taken, p_count, p_component, v_reason)
                            else format('No universal %s was available: %s.', p_component, v_reason) end,
    p_dedupe_suffix => gen_random_uuid()::text,
    p_patient_id    => p_patient_id,
    p_action_route  => '/blood-bank'
  );

  return query select unnest(v_ids);
end;
$$;

do $$
begin
  if to_regprocedure('public.place_orders(uuid, jsonb, jsonb)') is null
     or to_regprocedure('public.order_list_for_encounter(uuid)') is null then
    raise exception 'place_orders or order_list_for_encounter is missing after migration';
  end if;
end $$;
