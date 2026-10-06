-- A nurse places a clinic's protocol tests before the doctor sees the
-- patient.
--
-- Epic's team-based clinics have the MA or nurse place point-of-care tests
-- "per protocol - no cosign required": the urine dipstick, the malaria RDT,
-- the blood glucose, so the result is there when the doctor sees the
-- patient. Here only those who write plans could place a quick order
-- (place_orders, via order_list_for_encounter), so the nurse rooming the
-- patient could not.
--
-- 1. A clinic's quick order may be marked nurseProtocol (laboratory only):
--    the clinic's standing protocol says nursing may order it without a
--    doctor. Administrators set it with the clinic's quick orders.
--
-- 2. place_protocol_order(encounter, quick order id) places that order, and
--    only that order: the server builds the row from the clinic's own entry,
--    so nothing but the clinic's protocol tests can be placed this way. For
--    whoever carries out nursing care (nursing_care_plans, as verbal
--    orders), on an outpatient visit still open. It is requested in the
--    attending's name, whose patient it is and to whom the result goes, and
--    details.protocol records the protocol and the nurse who placed it.
--    A second tap on the same test while the first is open returns it.
--
-- 3. details.protocol is written by that function only (guard_protocol_order),
--    and kept when an update leaves it out (keep_order_details), as the
--    verbal-order keys are.

-- ---------------------------------------------------------------------------
-- 1. details.protocol is the server's.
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
    'dueFrom',
    -- Added (20261123100000).
    'protocol'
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

create or replace function public.guard_protocol_order()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_new jsonb := new.details -> 'protocol';
begin
  if auth.uid() is null or v_new is null then
    return new;
  end if;
  if coalesce(current_setting('app.protocol_order', true), '') = 'on' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.details -> 'protocol' = v_new then
    return new;
  end if;
  raise exception 'A protocol order is placed with place_protocol_order, not by writing it.'
    using errcode = '42501';
end;
$$;

revoke execute on function public.guard_protocol_order() from public, anon;

drop trigger if exists actions_guard_protocol_order on public.actions;
create trigger actions_guard_protocol_order
  before insert or update of details on public.actions
  for each row execute function public.guard_protocol_order();

-- ---------------------------------------------------------------------------
-- 2. Placing one.
-- ---------------------------------------------------------------------------
create or replace function public.place_protocol_order(
  p_encounter_id   uuid,
  p_quick_order_id text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc     public.encounters;
  v_entry   jsonb;
  v_tests   jsonb;
  v_detail  text;
  v_title   text;
  v_nurse   text;
  v_open    uuid;
  v_id      uuid := gen_random_uuid();
begin
  if auth.uid() is null then
    raise exception 'Sign in to place an order.' using errcode = '42501';
  end if;
  if not public.has_permission('nursing_care_plans')
     or not public.has_permission('view_patient_chart') then
    raise exception 'Protocol orders are placed by whoever carries out nursing care.'
      using errcode = '42501';
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id;
  if not found then
    raise exception 'That visit no longer exists.' using errcode = 'P0002';
  end if;
  if v_enc.type <> 'opd' then
    raise exception 'Protocol orders are placed on outpatient visits.' using errcode = '22023';
  end if;
  if public.opd_visit_state(v_enc) in ('done', 'cancelled', 'noShow') then
    raise exception 'This visit is not open; a protocol order goes on a visit under way.'
      using errcode = '22023';
  end if;

  select q into v_entry
    from public.outpatient_clinics c
    cross join lateral jsonb_array_elements(coalesce(c.quick_orders, '[]'::jsonb)) as q
   where c.id = v_enc.clinic_id
     and q ->> 'id' = p_quick_order_id
   limit 1;
  if v_entry is null then
    raise exception 'That quick order is not one of this visit''s clinic.' using errcode = 'P0002';
  end if;
  if coalesce(v_entry ->> 'kind', '') <> 'laboratory'
     or coalesce(v_entry ->> 'nurseProtocol', 'false') <> 'true' then
    raise exception '% is not on the clinic''s nursing protocol; a doctor orders it.',
      coalesce(v_entry ->> 'label', 'That order')
      using errcode = '42501';
  end if;

  -- One open order per protocol test: a second tap is the first order.
  select a.id into v_open
    from public.actions a
   where a.encounter_id = v_enc.id
     and a.category = 'laboratory'
     and a.details -> 'protocol' ->> 'quickOrderId' = p_quick_order_id
     and a.status not in ('completed', 'reported', 'cancelled', 'discontinued', 'rejected')
   limit 1;
  if v_open is not null then
    return v_open;
  end if;

  v_tests := case
    when jsonb_typeof(v_entry -> 'tests') = 'array' and jsonb_array_length(v_entry -> 'tests') > 0
      then v_entry -> 'tests'
    else jsonb_build_array(coalesce(v_entry ->> 'label', 'Laboratory Test'))
  end;
  select string_agg(t, ', ') into v_title from jsonb_array_elements_text(v_tests) as t;
  v_detail := nullif(trim(v_entry ->> 'detail'), '');
  select name into v_nurse from public.profiles where id = auth.uid();

  perform set_config('app.protocol_order', 'on', true);
  insert into public.actions
  select * from jsonb_populate_record(
    null::public.actions,
    jsonb_build_object(
      'id',              v_id,
      'plan_id',         public.encounter_order_list(v_enc.id),
      'patient_id',      v_enc.patient_id,
      'encounter_id',    v_enc.id,
      -- The attending's order, under the clinic's protocol: their patient,
      -- and the result is theirs to read.
      'requested_by_id', coalesce(v_enc.attending_id, auth.uid())::text,
      'priority',        'routine',
      'status',          'requested',
      'category',        'laboratory',
      'title',           v_title,
      'description',     v_detail,
      'details',         jsonb_build_object(
                           'tests',         v_tests,
                           'clinicalNotes', v_detail,
                           'protocol',      jsonb_build_object(
                             'clinicId',     v_enc.clinic_id,
                             'quickOrderId', p_quick_order_id,
                             'label',        v_entry ->> 'label',
                             'placedBy',     coalesce(v_nurse, 'Nursing'),
                             'placedById',   auth.uid(),
                             'placedAt',     now()
                           )
                         ),
      'created_at',      now(),
      'updated_at',      now()
    )
  );
  perform set_config('app.protocol_order', '', true);

  return v_id;
end;
$$;

comment on function public.place_protocol_order(uuid, text) is
  'Places one of the visit''s clinic''s nurse-protocol laboratory quick orders, for whoever carries out '
  'nursing care, in the attending''s name. Returns the order''s id (the open one, if already placed).';

revoke execute on function public.place_protocol_order(uuid, text) from public, anon;
grant execute on function public.place_protocol_order(uuid, text) to authenticated, service_role;
