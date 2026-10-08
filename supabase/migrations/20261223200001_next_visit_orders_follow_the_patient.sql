-- What the doctor ordered for the next visit starts when the patient comes,
-- whichever visit they come on.
--
-- release_orders_on_arrival (20261127100000) starts the orders held for an
-- outpatient visit when that visit is checked in. Only that visit's: so
-- - a missed visit rebooked from the Missed tab left its held labs and
--   imaging on the missed visit, where nothing would ever start them;
-- - a patient who came as a walk-in, while their return visit was still
--   booked, had their tests wait on the booking instead.
-- The haemoglobin before the dressing was simply not drawn.
--
-- On arrival, the orders held for this patient's other visits at the same
-- clinic - a booking still booked, or missed, due by the end of today in
-- the hospital - move to the visit they came on (details.movedFrom keeps
-- where from) and start with its own. A booking for a later day keeps its
-- orders: the six-week X-ray waits for the six-week visit. Cancelled and
-- signed-off visits are not touched.

create or replace function public.release_orders_on_arrival(p_encounter_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc   public.encounters;
  v_name  text;
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in to check a patient in.' using errcode = '42501';
  end if;
  select * into v_enc from public.encounters where id = p_encounter_id;
  -- Only once the patient is here: never on a visit still booked.
  if not found or v_enc.type <> 'opd'
     or public.opd_visit_state(v_enc) not in ('waiting', 'ready', 'inConsultation') then
    return 0;
  end if;

  -- Added (20261223200001): what was held for this patient's other visit at
  -- this clinic, due by today, comes with them.
  update public.actions a
     set encounter_id = v_enc.id,
         details      = coalesce(a.details, '{}'::jsonb)
                        || jsonb_build_object('movedFrom', a.encounter_id)
    from public.encounters o
   where a.encounter_id = o.id
     and o.id <> v_enc.id
     and o.patient_id = v_enc.patient_id
     and o.type = 'opd'
     and o.clinic_id is not distinct from v_enc.clinic_id
     and public.opd_visit_state(o) in ('booked', 'noShow')
     and public.hospital_day(o."timestamp") <= public.hospital_day(now())
     and lower(a.status) = 'held'
     and a.details ->> 'releaseOn' = 'arrival';

  select name into v_name from public.profiles where id = auth.uid();
  update public.actions
     set status  = coalesce(nullif(btrim(details ->> 'releaseStatus'), ''), 'requested'),
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'releasedAt',   date_trunc('milliseconds', now()),
           'releasedBy',   coalesce(v_name, 'Staff'),
           'releasedById', auth.uid()
         )
   where encounter_id = p_encounter_id
     and lower(status) = 'held'
     and details ->> 'releaseOn' = 'arrival';
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

comment on function public.release_orders_on_arrival(uuid) is
  'Starts the orders held for an outpatient visit''s arrival, once it has arrived, with those held for the '
  'patient''s other booked or missed visit at the same clinic due by today. Called by set_opd_visit_state.';

revoke execute on function public.release_orders_on_arrival(uuid) from public, anon;
grant execute on function public.release_orders_on_arrival(uuid) to authenticated, service_role;

-- movedFrom is kept as the rest of an order's provenance is: as
-- 20261214200000, with it added.
create or replace function public.keep_order_details()
returns trigger
language plpgsql
set search_path to 'public'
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
    'protocol',
    -- Added (20261127100000).
    'releaseOn',
    -- Added (20261214200000).
    'cancelReason', 'cancelledAt', 'cancelledBy', 'cancelledById',
    -- Added (20261223200001).
    'movedFrom'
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
