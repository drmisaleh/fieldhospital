-- Migration: 20261105100000_verbal_orders_have_their_own_permission.sql
-- Description: Entering a verbal or telephone order is its own permission.
--
-- enter_verbal_order was gated on nursing_care_plans, so a role could not
-- keep the ward's care plans without also taking orders by telephone, nor
-- take them without the care plans: there was no switch for it on the roles
-- screen.
--
--   - enter_verbal_order (the permission) is new, and granted to every role
--     that holds nursing_care_plans today, and to admin: nobody who enters
--     verbal orders now loses it.
--   - enter_verbal_order (the function) checks it; the rest of the function
--     is as 20261103100000 left it.
--   - Who may be named as having given the order, and who cosigns it, is
--     unchanged: whoever may place orders (create_clinical_plan).

-- ---------------------------------------------------------------------------
-- 1. Grant
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['enter_verbal_order']) as code
),
updated_at = now()
where (id = 'admin' or permissions @> array['nursing_care_plans'])
  and not permissions @> array['enter_verbal_order'];

-- ---------------------------------------------------------------------------
-- 2. The function checks it
--
-- As 20261103100000, but for the permission.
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
  if not public.has_permission('enter_verbal_order') then
    raise exception 'Your role may not enter verbal or telephone orders.'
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
-- 3. Assertion
--
-- Fail rather than deploy verbal orders nobody may enter.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from public.roles
     where id = 'admin' and permissions @> array['enter_verbal_order']
  ) then
    raise exception 'admin does not hold enter_verbal_order.';
  end if;
  if exists (
    select 1 from public.roles
     where permissions @> array['nursing_care_plans']
       and not permissions @> array['enter_verbal_order']
  ) then
    raise exception 'A role that entered verbal orders has lost them.';
  end if;
end $$;
