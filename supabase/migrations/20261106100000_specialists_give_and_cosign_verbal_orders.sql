-- Migration: 20261106100000_specialists_give_and_cosign_verbal_orders.sql
-- Description: Whoever may give a verbal order, and cosign it, is its own
--              permission: the doctors, the specialists among them.
--
-- The doctor named on a verbal or telephone order, and whoever cosigned
-- it, had to be someone who may place orders (create_clinical_plan). That
-- left out the specialists who prescribe without writing plans - an
-- anaesthetist's order from theatre or recovery could not be taken, nor
-- cosigned. Surgeons, anaesthetists, obstetricians and the rest are
-- doctors.
--
--   - cosign_verbal_order is new, and granted to admin and every role that
--     places orders or prescribes (create_clinical_plan or
--     prescribe_medication): the doctors, whatever the role is called.
--   - enter_verbal_order names only someone who holds it; cosign_order
--     needs it. Both otherwise as before (20261105100000, 20261016100000).

-- ---------------------------------------------------------------------------
-- 1. Grant
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['cosign_verbal_order']) as code
),
updated_at = now()
where (id = 'admin'
       or permissions && array['create_clinical_plan', 'prescribe_medication'])
  and not permissions @> array['cosign_verbal_order'];

-- ---------------------------------------------------------------------------
-- 2. Who is named on a verbal order
--
-- As 20261105100000, but for the permission.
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
     or not (p_ordered_by = any (public.users_with_permission('cosign_verbal_order'))) then
    raise exception 'Name the doctor who gave the order: someone who may give and cosign verbal orders.'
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
-- 3. Who cosigns it
--
-- As 20261016100000, but for the permission.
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
  if not public.has_permission('cosign_verbal_order') then
    raise exception 'Your role may not cosign verbal or telephone orders.' using errcode = '42501';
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
  'Cosigns a verbal or telephone order, for whoever may give one '
  '(cosign_verbal_order).';

-- ---------------------------------------------------------------------------
-- 4. Assertion
--
-- No doctor who could be named or cosign yesterday is left out today.
-- ---------------------------------------------------------------------------
do $$
begin
  if exists (
    select 1 from public.roles
     where (id = 'admin' or permissions @> array['create_clinical_plan'])
       and not permissions @> array['cosign_verbal_order']
  ) then
    raise exception 'A role that could cosign verbal orders has lost it.';
  end if;
end $$;
