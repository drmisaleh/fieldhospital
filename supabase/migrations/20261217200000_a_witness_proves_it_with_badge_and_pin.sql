-- A witness proves who they are with their badge and PIN, on the device the
-- dose is given from, without signing in there; and the giver is whoever is
-- signed in, not whoever the app names.
--
-- The second check on a controlled drug, an infusion or a blood unit was a
-- name chosen from a list of every member of staff, or for blood a badge
-- read without its PIN: anyone holding a colleague's card, or a nurse alone
-- with a dropdown, could record a two-person check that one person made.
-- And the infusion and transfusion functions took the giver, the performer
-- and the stopper from the app, so the witness could be compared with a
-- giver who was not there, and an event time ahead of now accrued volume
-- into the fluid balance that never ran.
--
--   1. witness_attestations: one row per check, readable by nobody.
--   2. attest_witness(order, purpose, badge, PIN, device), for whoever may
--      give medication: the badge and PIN are checked as a badge sign-in
--      checks them (badge_verify_pin: the same lockout and rate limits),
--      but no session is made. The witness must be someone else and may
--      give medication. The attestation is good for ten minutes, for that
--      order, for the nurse who asked, once.
--   3. record_medication_administration, record_transfusion_event and
--      record_infusion_event take the witness from an attestation and
--      nowhere else; a controlled drug is not charted without one, nor a
--      blood unit started. The infusion and transfusion functions take the
--      giver from the session and refuse an event time ahead of now.
--   4. administer_medication_stock takes a dose's witness from the dose.
--   5. prescribe_medication_order: an order, its doses and its trail entry
--      in one transaction. The app wrote them in three calls, and reported
--      "was NOT started" when the second failed with the order already in.

-- ---------------------------------------------------------------------------
-- 1. Attestations
-- ---------------------------------------------------------------------------
create table if not exists public.witness_attestations (
  id            uuid primary key default gen_random_uuid(),
  witness_id    uuid not null references public.profiles (id) on delete cascade,
  requested_by  uuid not null references public.profiles (id) on delete cascade,
  order_id      uuid not null references public.medication_orders (id) on delete cascade,
  purpose       text not null check (purpose in ('medication', 'transfusion')),
  badge_no      text,
  device_id     text,
  created_at    timestamptz not null default now(),
  expires_at    timestamptz not null default now() + interval '10 minutes',
  consumed_at   timestamptz
);

create index if not exists witness_attestations_requested_by_idx
  on public.witness_attestations (requested_by, created_at desc);

alter table public.witness_attestations enable row level security;
revoke all on public.witness_attestations from anon, authenticated;

comment on table public.witness_attestations is
  'A second person''s badge-and-PIN check, for one order and one nurse, used once. Only reachable through SECURITY DEFINER functions.';

-- ---------------------------------------------------------------------------
-- 2. The check
-- ---------------------------------------------------------------------------
create or replace function public.attest_witness(
  p_order_id    uuid,
  p_purpose     text,
  p_badge_token text,
  p_badge_no    text,
  p_manual_code text,
  p_pin         text,
  p_device_id   text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid       uuid := auth.uid();
  v_token     text;
  v_no        text;
  v_code      text;
  v_digits    text;
  v_identity  jsonb;
  v_witness   uuid;
  v_perms     text[];
  v_order     public.medication_orders;
  v_id        uuid;
  v_expires   timestamptz;
  v_my_name   text;
begin
  if v_uid is null then
    raise exception 'Sign in to ask for a witness.' using errcode = '42501';
  end if;
  if not public.has_permission('administer_medication') then
    raise exception 'A witness is asked for by whoever is giving the medication.' using errcode = '42501';
  end if;
  if p_purpose not in ('medication', 'transfusion') then
    raise exception 'A witness checks a medication or a transfusion.' using errcode = '22023';
  end if;
  select * into v_order from public.medication_orders where id = p_order_id;
  if not found then
    raise exception 'That order no longer exists.' using errcode = 'P0002';
  end if;

  -- What badge-auth hashes: the QR token, or the printed number and code.
  if nullif(btrim(coalesce(p_badge_token, '')), '') is not null then
    if p_badge_token !~ '^[A-Za-z0-9_-]{20,128}$' then
      return jsonb_build_object('status', 'badge_unknown');
    end if;
    v_token := encode(digest(p_badge_token, 'sha256'), 'hex');
  else
    v_digits := regexp_replace(upper(coalesce(p_badge_no, '')), '[^A-Z0-9]', '', 'g');
    if v_digits like 'B%' then
      v_digits := substr(v_digits, 2);
    end if;
    v_code := regexp_replace(upper(coalesce(p_manual_code, '')), '[^A-Z0-9]', '', 'g');
    if v_digits !~ '^[0-9]{1,8}$' or v_code = '' then
      return jsonb_build_object('status', 'badge_unknown');
    end if;
    v_no := 'B-' || lpad(v_digits, 4, '0');
    v_code := encode(digest(v_code, 'sha256'), 'hex');
  end if;

  -- Never raises for a wrong PIN, so the lockout counter it keeps stands;
  -- nothing below raises either.
  v_identity := public.badge_verify_pin(v_token, v_no, v_code, p_pin, p_device_id);
  if v_identity ->> 'status' <> 'ok' then
    return v_identity - 'email';
  end if;
  v_witness := (v_identity ->> 'userId')::uuid;

  if v_witness = v_uid then
    return jsonb_build_object('status', 'same_person');
  end if;
  select r.permissions into v_perms
    from public.profiles p join public.roles r on r.id = p.role
   where p.id = v_witness;
  if not ('administer_medication' = any (coalesce(v_perms, '{}'))) then
    return jsonb_build_object('status', 'not_permitted', 'name', v_identity ->> 'name');
  end if;

  insert into public.witness_attestations (witness_id, requested_by, order_id, purpose, badge_no, device_id)
  values (v_witness, v_uid, v_order.id, p_purpose, v_identity ->> 'badgeNo', nullif(p_device_id, ''))
  returning id, expires_at into v_id, v_expires;

  select name into v_my_name from public.profiles where id = v_uid;
  perform public._credential_audit(
    v_witness, 'witness_attested',
    format('Witnessed %s of %s for %s on %s', p_purpose, v_order.medication_name,
           coalesce(v_my_name, 'a colleague'), coalesce(nullif(p_device_id, ''), 'unknown device')),
    null, v_witness::text, v_identity ->> 'name');

  return jsonb_build_object(
    'status', 'ok',
    'attestationId', v_id,
    'witnessId', v_witness,
    'name', v_identity ->> 'name',
    'roleName', v_identity ->> 'roleName',
    'badgeNo', v_identity ->> 'badgeNo',
    'expiresAt', v_expires);
end;
$$;

comment on function public.attest_witness(uuid, text, text, text, text, text, text) is
  'A second person''s badge and PIN, checked without signing them in; returns a one-time attestation for that order.';

revoke execute on function public.attest_witness(uuid, text, text, text, text, text, text) from public, anon;
grant execute on function public.attest_witness(uuid, text, text, text, text, text, text) to authenticated;

-- The witness an attestation names, once: for [p_order_id], [p_purpose], the
-- nurse signed in, within ten minutes. Null for no attestation.
create or replace function public._consume_witness_attestation(p_id uuid, p_order_id uuid, p_purpose text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.witness_attestations;
begin
  if p_id is null then
    return null;
  end if;
  select * into v_row from public.witness_attestations where id = p_id for update;
  if not found
     or v_row.requested_by <> auth.uid()
     or v_row.order_id <> p_order_id
     or v_row.purpose <> p_purpose then
    raise exception 'That witness check is not for this.' using errcode = '42501', hint = 'witness_invalid';
  end if;
  if v_row.consumed_at is not null then
    raise exception 'That witness check has been used. Ask them to scan their badge again.'
      using errcode = '42501', hint = 'witness_used';
  end if;
  if v_row.expires_at < now() then
    raise exception 'That witness check has expired. Ask them to scan their badge again.'
      using errcode = '42501', hint = 'witness_expired';
  end if;
  update public.witness_attestations set consumed_at = now() where id = p_id;
  return v_row.witness_id;
end;
$$;

revoke execute on function public._consume_witness_attestation(uuid, uuid, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Charting a dose: the witness from an attestation
-- ---------------------------------------------------------------------------
create or replace function public.record_medication_administration(
  p_order_id   uuid,
  p_dose       jsonb,
  p_overrides  jsonb default '{}'::jsonb,
  p_request_id uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid        uuid := auth.uid();
  v_order      public.medication_orders;
  v_occ        public.medication_occurrences;
  v_status     public.administration_status;
  v_counts     boolean;
  v_event      text := nullif(btrim(coalesce(p_dose ->> 'eventType', '')), '');
  v_at         timestamptz;
  v_sched      timestamptz;
  v_occ_id     uuid;
  v_witness    uuid;
  v_existing   uuid;
  v_hold       text := nullif(btrim(coalesce(p_overrides ->> 'holdReason', '')), '');
  v_prn        text := nullif(btrim(coalesce(p_overrides ->> 'prnReason', '')), '');
  v_allergy_ok boolean := coalesce((p_overrides ->> 'allergyAcknowledged')::boolean, false);
  v_allergy    text := nullif(btrim(coalesce(p_overrides ->> 'allergyReason', '')), '');
  v_tags       text[] := '{}';
  v_logs       jsonb := '[]'::jsonb;
  v_notes      text;
  v_id         uuid;
  v_unit       text;
  -- PRN
  v_min_int    int;
  v_max_doses  int;
  v_max_amt    numeric;
  v_max_unit   text;
  v_count      int;
  v_sum        numeric;
  v_unknown    boolean;
  v_last       timestamptz;
  v_proposed   numeric;
  v_limit      text;
  -- Allergy
  v_conflicts  jsonb;
  v_unacked    jsonb;
  v_names      text;
begin
  if v_uid is null then
    raise exception 'Sign in to chart a dose.' using errcode = '42501';
  end if;
  if not public.has_permission('administer_medication') then
    raise exception 'Charting a dose is for whoever may give medication.' using errcode = '42501';
  end if;

  if p_request_id is not null then
    select id into v_existing from public.medication_administration where request_id = p_request_id;
    if found then
      return v_existing;
    end if;
  end if;

  select * into v_order from public.medication_orders where id = p_order_id for update;
  if not found then
    raise exception 'That order no longer exists.' using errcode = 'P0002';
  end if;
  if v_order.order_kind = 'prescription' then
    raise exception 'A prescription is taken at home; its doses are not charted here.'
      using errcode = '22023';
  end if;

  begin
    v_status := (p_dose ->> 'status')::public.administration_status;
  exception when others then
    raise exception 'A dose is charted as given, delayed, held, refused, missed or not available.'
      using errcode = '22023';
  end;
  if v_status is null or v_status = 'scheduled' then
    raise exception 'A dose is charted as given, delayed, held, refused, missed or not available.'
      using errcode = '22023';
  end if;
  v_counts := v_status in ('given', 'delayed');

  -- Infusion, transfusion and pump events have their own functions.
  if v_event is not null and v_event not in ('bolusStart', 'bolusComplete', 'volumeCheck') then
    raise exception 'That event is recorded from the infusion or transfusion controls.'
      using errcode = '22023';
  end if;

  if v_order.status::text not in ('active', 'onHold') then
    raise exception '% is %; a dose is not charted against it.',
        v_order.medication_name, lower(v_order.status::text)
      using errcode = 'P0001', hint = 'order_closed';
  end if;
  if v_order.status = 'onHold' and v_counts then
    if v_hold is null then
      raise exception '% is on hold. Giving it needs a reason.', v_order.medication_name
        using errcode = 'P0001', hint = 'order_on_hold';
    end if;
    v_tags := v_tags || format('HOLD OVERRIDDEN (%s)', v_hold);
    v_logs := v_logs || jsonb_build_object(
      'type', 'holdOverride', 'reason', v_hold,
      'notes', 'Administered while order status was onHold');
  end if;

  begin
    v_at := coalesce((p_dose ->> 'administeredTime')::timestamptz, now());
    v_sched := (p_dose ->> 'scheduledTime')::timestamptz;
  exception when others then
    raise exception 'The time given could not be read.' using errcode = '22023';
  end;
  if v_at > now() + interval '5 minutes' then
    raise exception 'A dose is charted at the time it was given, which cannot be later than now.'
      using errcode = '22023', hint = 'future_time';
  end if;
  if v_at < now() - interval '7 days' then
    raise exception 'A dose given more than a week ago is not charted here.'
      using errcode = '22023', hint = 'too_old';
  end if;

  -- The slot: by id, or the order's slot within five minutes of the time.
  v_occ_id := public.try_uuid(p_dose ->> 'doseOccurrenceId');
  if v_occ_id is not null then
    select * into v_occ from public.medication_occurrences where id = v_occ_id for update;
    if not found or v_occ.medication_order_id <> v_order.id then
      raise exception 'That dose slot is not one of this order''s.' using errcode = '22023';
    end if;
  elsif v_sched is not null then
    select * into v_occ from public.medication_occurrences
     where medication_order_id = v_order.id
       and abs(extract(epoch from scheduled_date_time - v_sched)) < 300
     order by abs(extract(epoch from scheduled_date_time - v_sched))
     limit 1
     for update;
  end if;
  if v_occ.id is not null then
    v_sched := coalesce(v_sched, v_occ.scheduled_date_time);
  end if;

  -- Once per slot; once for a STAT or single dose.
  if v_counts and v_event is null then
    select id into v_existing
      from public.medication_administration m
     where m.medication_order_id = v_order.id
       and m.event_type is null
       and m.status in ('given', 'delayed')
       and ((v_occ.id is not null and m.dose_occurrence_id = v_occ.id)
         or (v_sched is not null and m.scheduled_time is not null
             and abs(extract(epoch from m.scheduled_time - v_sched)) < 1800)
         or (v_order.schedule ->> 'kind' = 'oneTime')
         or (v_order.course ->> 'kind' = 'singleDose'))
     limit 1;
    if found then
      raise exception 'This dose is already charted.'
        using errcode = 'P0001', hint = 'duplicate_dose', detail = v_existing::text;
    end if;
  end if;

  v_unit := coalesce(nullif(btrim(p_dose ->> 'administeredDoseUnit'), ''), v_order.unit);

  -- PRN limits, at the time it was given, over every version and encounter.
  if v_counts and v_event is null and v_order.schedule ->> 'kind' = 'prn' then
    v_min_int := coalesce((v_order.schedule ->> 'minIntervalMinutes')::int, 240);
    v_max_doses := (v_order.schedule ->> 'maxDosesPer24h')::int;
    v_max_amt := (v_order.schedule ->> 'maxDoseAmountPer24h')::numeric;
    v_max_unit := nullif(btrim(coalesce(v_order.schedule ->> 'maxDoseUnit', '')), '');
    if v_max_unit is null then
      v_max_amt := null;
    end if;
    if v_max_doses is null and v_max_amt is null then
      v_max_doses := 4;
    end if;

    select count(*),
           sum(public._dose_amount_in(p.amount, p.unit, v_max_unit)),
           bool_or(public._dose_amount_in(p.amount, p.unit, v_max_unit) is null)
      into v_count, v_sum, v_unknown
      from public.medication_administration m
      cross join lateral public._dose_parts(m.dose_given, m.administered_dose_unit) p
     where m.medication_order_id in (select public.medication_order_lineage(v_order.id))
       and m.patient_id = v_order.patient_id
       and m.status in ('given', 'delayed')
       and coalesce(m.administered_time, m.created_at) > v_at - interval '24 hours'
       and coalesce(m.administered_time, m.created_at) <= v_at;

    select max(coalesce(m.administered_time, m.created_at)) into v_last
      from public.medication_administration m
     where m.medication_order_id in (select public.medication_order_lineage(v_order.id))
       and m.patient_id = v_order.patient_id
       and m.status in ('given', 'delayed')
       and abs(extract(epoch from coalesce(m.administered_time, m.created_at) - v_at)) < v_min_int * 60;

    if v_max_amt is not null then
      select public._dose_amount_in(p.amount, p.unit, v_max_unit) into v_proposed
        from public._dose_parts(p_dose ->> 'doseGiven', v_unit) p;
      if coalesce(v_unknown, false) then
        v_limit := 'An earlier dose in the last 24 hours cannot be counted against the '
                   || trim_scale(v_max_amt) || ' ' || v_max_unit || ' ceiling.';
      elsif v_proposed is null then
        v_limit := 'This dose cannot be counted against the '
                   || trim_scale(v_max_amt) || ' ' || v_max_unit || ' ceiling.';
      elsif coalesce(v_sum, 0) + v_proposed > v_max_amt then
        v_limit := format('This dose would exceed the 24-hour ceiling: %s of %s %s given.',
                          trim_scale(coalesce(v_sum, 0)), trim_scale(v_max_amt), v_max_unit);
      end if;
    end if;
    if v_limit is null and v_max_doses is not null and v_count >= v_max_doses then
      v_limit := format('Max 24-hour dose limit (%s doses) reached.', v_max_doses);
    end if;
    if v_limit is null and v_last is not null then
      v_limit := format('Another dose was given within %s minutes (at %s).',
                        v_min_int, to_char(v_last at time zone 'UTC', 'HH24:MI "UTC"'));
    end if;

    if v_limit is not null then
      if v_prn is null then
        raise exception '%', v_limit using errcode = 'P0001', hint = 'prn_limit';
      end if;
      v_tags := v_tags || format('PRN LIMIT OVERRIDDEN (%s): %s', v_limit, v_prn);
      v_logs := v_logs || jsonb_build_object('type', 'prnOverride', 'reason', v_prn, 'notes', v_limit);
    end if;
  end if;

  -- The allergy record as it is now.
  if v_counts and coalesce(v_order.therapy_category, 'medication') <> 'bloodProduct' then
    select coalesce(jsonb_agg(to_jsonb(c)), '[]'::jsonb) into v_conflicts
      from public.allergy_conflicts(v_order.patient_id, v_order.drug_product_id,
                                    v_order.medication_name, v_order.generic_name) c
     where c.tier <> 'info';
    if jsonb_array_length(v_conflicts) > 0 then
      select coalesce(jsonb_agg(c), '[]'::jsonb) into v_unacked
        from jsonb_array_elements(v_conflicts) c
       where not exists (
         select 1 from jsonb_array_elements(coalesce(v_order.allergy_conflicts, '[]'::jsonb)) p
          where p ->> 'patient_allergy_id' = c ->> 'patient_allergy_id'
            and (case p ->> 'tier' when 'hardStop' then 2 when 'warning' then 1 else 0 end)
             >= (case c ->> 'tier' when 'hardStop' then 2 when 'warning' then 1 else 0 end));
      select string_agg(c ->> 'substance', ', ') into v_names from jsonb_array_elements(v_conflicts) c;

      if not v_allergy_ok then
        raise exception '% runs into the patient''s allergy record.', v_order.medication_name
          using errcode = 'P0001', hint = 'allergy_conflict',
                detail = jsonb_build_object('medication_name', v_order.medication_name,
                                            'conflicts', v_conflicts)::text;
      end if;
      if jsonb_array_length(v_unacked) > 0 and (
           v_allergy is null
           or (exists (select 1 from jsonb_array_elements(v_unacked) c where c ->> 'tier' = 'hardStop')
               and length(v_allergy) < public.allergy_override_min_reason())) then
        raise exception 'An allergy recorded since % was prescribed needs your reason to give it.',
            v_order.medication_name
          using errcode = 'P0001', hint = 'allergy_reason',
                detail = jsonb_build_object('medication_name', v_order.medication_name,
                                            'conflicts', v_unacked)::text;
      end if;

      if jsonb_array_length(v_unacked) = 0 then
        v_tags := v_tags || format('ALLERGY ACKNOWLEDGED (%s): prescribed because "%s"%s',
          v_names, coalesce(nullif(btrim(v_order.allergy_override_reason), ''), 'Accepted when prescribed'),
          case when v_allergy is null then '' else '; ' || v_allergy end);
      else
        v_tags := v_tags || format('ALLERGY OVERRIDDEN (%s): %s', v_names, v_allergy);
      end if;
      v_logs := v_logs || jsonb_build_object(
        'type', 'allergyOverride',
        'reason', coalesce(v_allergy, 'Given as prescribed, allergy acknowledged'),
        'notes', 'Administered although the allergy record matches: ' || v_names);
    end if;
  end if;

  -- The witness is whoever proved it with their badge and PIN on this
  -- device for this order (attest_witness), never a name the app sends.
  v_witness := public._consume_witness_attestation(
    public.try_uuid(p_dose ->> 'witnessAttestationId'), v_order.id, 'medication');
  if v_counts and v_witness is null and exists (
       select 1 from public.drug_products d where d.id = v_order.drug_product_id and d.is_controlled) then
    raise exception 'A controlled drug needs a witness: the second person scans their badge and enters their PIN.'
      using errcode = 'P0001', hint = 'witness_required';
  end if;

  v_notes := nullif(array_to_string(
    v_tags || coalesce(nullif(btrim(coalesce(p_dose ->> 'notes', '')), ''), null), ' • '), '');

  insert into public.medication_administration (
    medication_order_id, dose_occurrence_id, medication_name, patient_id, encounter_id,
    scheduled_time, administered_time, dose_given, administered_dose_unit, route_used,
    status, reason_not_given, notes, administered_by_id, witness_id, event_type,
    volume_ml, lot_number, request_id
  ) values (
    v_order.id, v_occ.id, v_order.medication_name, v_order.patient_id, v_order.encounter_id,
    v_sched, v_at, nullif(btrim(coalesce(p_dose ->> 'doseGiven', '')), ''), v_unit,
    nullif(btrim(coalesce(p_dose ->> 'routeUsed', '')), ''),
    v_status, nullif(btrim(coalesce(p_dose ->> 'reasonNotGiven', '')), ''), v_notes,
    v_uid::text, v_witness::text, v_event,
    (p_dose ->> 'volumeMl')::numeric, nullif(btrim(coalesce(p_dose ->> 'lotNumber', '')), ''),
    p_request_id
  )
  returning id into v_id;

  if v_occ.id is not null then
    update public.medication_occurrences
       set status = case v_status
                      when 'given' then 'administered'
                      when 'delayed' then 'administered'
                      when 'held' then 'held'
                      when 'refused' then 'refused'
                      else 'notGiven'
                    end::public.dose_occurrence_status,
           administration_event_id = v_id
     where id = v_occ.id;
  end if;

  insert into public.medication_order_actions
    (medication_order_id, medication_name, action_type, performed_at, performed_by_id, reason, notes, plan_id)
  select v_order.id, v_order.medication_name, (l ->> 'type')::public.medication_order_action_type,
         now(), v_uid::text, l ->> 'reason', l ->> 'notes', v_order.plan_id
    from jsonb_array_elements(v_logs) l;

  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3b. A transfusion step: the giver signed in, the witness attested
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.record_transfusion_event(p_order_id uuid, p_observation jsonb, p_administration jsonb DEFAULT NULL::jsonb, p_vitals jsonb DEFAULT NULL::jsonb, p_hold_reason text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid       text := auth.uid()::text;
  v_order     public.medication_orders%rowtype;
  v_event     text := p_administration ->> 'event_type';
  v_timepoint text := p_observation ->> 'timepoint';
  v_at        timestamptz := coalesce(nullif(p_observation ->> 'observed_at', '')::timestamptz, now());
  v_unit_mar  uuid := nullif(p_observation ->> 'administration_id', '')::uuid;
  -- Whoever is signed in gives it; the app does not name them.
  v_by        text := auth.uid()::text;
  v_witness   uuid;
  v_vitals_id uuid;
  v_admin_id  uuid;
  v_obs_id    uuid;
  v_unit_id   uuid;
  v_refusal   text;
  v_unit      public.blood_units;
begin
  if auth.uid() is null then
    raise exception 'Recording a transfusion requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('administer_medication') then
    raise exception 'Recording a transfusion requires the administer_medication permission.'
      using errcode = '42501';
  end if;

  if v_at > now() + interval '5 minutes'
     or nullif(p_administration ->> 'administered_time', '')::timestamptz > now() + interval '5 minutes' then
    raise exception 'A transfusion step is recorded when it happened, which cannot be later than now.'
      using errcode = '22023';
  end if;

  if coalesce(v_timepoint, '') not in ('baseline', 'fifteenMinutes', 'completion', 'reaction') then
    raise exception 'Not a transfusion observation.' using errcode = '22023';
  end if;
  if p_administration is not null
     and coalesce(v_event, '') not in ('transfusionStart', 'transfusionComplete', 'reaction') then
    raise exception 'Not a transfusion event: a unit is started, completed or stopped for a reaction.'
      using errcode = '22023';
  end if;
  if p_hold_reason is not null and v_timepoint <> 'reaction' then
    raise exception 'Only a reaction holds a transfusion order.' using errcode = '22023';
  end if;

  select * into v_order from public.medication_orders where id = p_order_id for update;
  if not found then
    raise exception 'Medication order % no longer exists.', p_order_id using errcode = 'P0002';
  end if;
  if coalesce(v_order.therapy_category, '') <> 'bloodProduct' then
    raise exception 'Medication order % is not a blood order.', p_order_id using errcode = '22023';
  end if;
  if v_order.status::text <> 'active' then
    raise exception 'This transfusion order is %, so nothing more can be given on it.',
      case v_order.status::text when 'onHold' then 'on hold' else v_order.status::text end
      using errcode = '22023';
  end if;
  if v_unit_mar is not null and not exists (
    select 1 from public.medication_administration
     where id = v_unit_mar
       and medication_order_id = v_order.id
       and event_type = 'transfusionStart'
  ) then
    raise exception 'That unit was not started on this order.' using errcode = '22023';
  end if;

  -- Which unit this step is about: named on a start, carried from the start
  -- on every step after it. A later step cannot name a different one.
  if v_event = 'transfusionStart' then
    v_unit_id := nullif(p_administration ->> 'blood_unit_id', '')::uuid;
  else
    select blood_unit_id into v_unit_id
      from public.medication_administration where id = v_unit_mar;
  end if;

  -- The second nurse's check, and the interlock behind it.
  -- The second check is a person who proved it with their badge and PIN on
  -- this device (attest_witness): not a name picked from a list, and not a
  -- badge read without its PIN.
  if p_administration is not null then
    v_witness := public._consume_witness_attestation(
      nullif(p_administration ->> 'witness_attestation_id', '')::uuid, v_order.id, 'transfusion');
    p_administration := (p_administration - 'witness_id' - 'witness_attestation_id')
      || case when v_witness is null then '{}'::jsonb
              else jsonb_build_object('witness_id', v_witness::text) end;
  end if;
  if v_event = 'transfusionStart' then
    if v_witness is null then
      raise exception 'A second nurse must check the unit before it is started: they scan their badge and enter their PIN.'
        using errcode = '42501';
    end if;
    if nullif(p_administration ->> 'blood_unit_number', '') is null then
      raise exception 'Record the unit''s number before starting it.' using errcode = '22023';
    end if;
    if v_unit_id is null then
      raise exception 'Scan or select the unit: a typed number is not enough to start a transfusion.'
        using errcode = '22023';
    end if;

    -- What two people reading a label cannot verify.
    v_refusal := public.transfusion_start_refusal_reason(v_unit_id, v_order.patient_id);
    if v_refusal is not null then
      raise exception '%', v_refusal using errcode = 'P0001';
    end if;
  end if;

  -- 1. The vitals.
  if p_vitals is not null then
    insert into public.vitals
      (patient_id, encounter_id, "timestamp", blood_pressure, heart_rate, temperature,
       respiratory_rate, spo2, created_by, taken_by, is_critical, critical_summary)
    values (
      v_order.patient_id,
      v_order.encounter_id,
      coalesce(nullif(p_vitals ->> 'timestamp', '')::timestamptz, v_at),
      nullif(p_vitals ->> 'blood_pressure', ''),
      (p_vitals ->> 'heart_rate')::int,
      (p_vitals ->> 'temperature')::numeric,
      (p_vitals ->> 'respiratory_rate')::int,
      (p_vitals ->> 'spo2')::int,
      coalesce(nullif(p_vitals ->> 'created_by', ''), v_uid),
      coalesce(nullif(p_vitals ->> 'taken_by', ''), v_uid),
      coalesce((p_vitals ->> 'is_critical')::boolean, false),
      nullif(p_vitals ->> 'critical_summary', '')
    )
    returning id into v_vitals_id;
  end if;

  -- 2. The MAR record.
  if p_administration is not null then
    insert into public.medication_administration
    select * from jsonb_populate_record(
      null::public.medication_administration,
      p_administration || jsonb_build_object(
        'id',                  gen_random_uuid(),
        'medication_order_id', v_order.id,
        'patient_id',          v_order.patient_id,
        'encounter_id',        v_order.encounter_id,
        'medication_name',     v_order.medication_name,
        'blood_unit_id',       to_jsonb(v_unit_id),
        'administered_time',   coalesce(nullif(p_administration -> 'administered_time', 'null'::jsonb),
                                        to_jsonb(v_at)),
        'administered_by_id',  v_by,
        'is_amended',          false,
        'amended_by_id',       null,
        'amendment_reason',    null,
        'amended_at',          null,
        'created_at',          now()
      )
    )
    returning id into v_admin_id;
  end if;

  -- 3. The observation, against the unit's start.
  insert into public.transfusion_observations
    (patient_id, encounter_id, medication_order_id, administration_id, unit_number,
     blood_unit_id, timepoint, observed_at, vitals_id, recorded_by_id, reaction, notes)
  values (
    v_order.patient_id,
    v_order.encounter_id,
    v_order.id,
    coalesce(v_unit_mar, v_admin_id),
    nullif(p_observation ->> 'unit_number', ''),
    v_unit_id,
    v_timepoint,
    v_at,
    v_vitals_id,
    coalesce(nullif(p_observation ->> 'recorded_by_id', ''), v_uid),
    case when jsonb_typeof(p_observation -> 'reaction') = 'object' then p_observation -> 'reaction' end,
    nullif(p_observation ->> 'notes', '')
  )
  returning id into v_obs_id;

  -- 4. The unit's own end. A completion or a reaction is terminal for the
  --    bag: a unit stopped for a reaction does not go back on the shelf, it
  --    goes to the laboratory with the patient's sample.
  if v_unit_id is not null and v_event in ('transfusionComplete', 'reaction') then
    select * into v_unit from public.blood_units where id = v_unit_id for update;
    if found and v_unit.status = 'issued' then
      perform public.record_blood_unit_event(
        v_unit, 'transfused',
        case when v_event = 'reaction' then 'Stopped for a reaction' else 'Transfused' end,
        v_order.patient_id);
      update public.blood_units
         set status = 'transfused', updated_at = now()
       where id = v_unit.id;
    end if;
  end if;

  -- 5. After a reaction, the order waits for a doctor.
  if p_hold_reason is not null then
    update public.medication_orders
       set status = 'onHold', updated_at = now()
     where id = v_order.id;
    insert into public.medication_order_actions
      (id, medication_order_id, medication_name, action_type, performed_by_id, performed_at, reason)
    values
      (gen_random_uuid(), v_order.id, v_order.medication_name, 'hold', v_uid, v_at, p_hold_reason);
  end if;

  return coalesce(v_admin_id, v_obs_id);
end;
$function$

;

-- ---------------------------------------------------------------------------
-- 3c. An infusion event: the giver signed in, no time ahead of now
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.record_infusion_event(p_order_id uuid, p_event_time timestamp with time zone, p_required_statuses text[], p_next_status text, p_next_state jsonb, p_administration jsonb, p_action jsonb, p_stop jsonb DEFAULT NULL::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid        text := auth.uid()::text;
  v_order      public.medication_orders%rowtype;
  v_state      jsonb;
  v_since      timestamptz;
  v_accrued    timestamptz;
  v_from       timestamptz;
  v_rate       numeric;
  v_total      numeric;
  v_volume     numeric;
  v_running    boolean := (p_next_state ->> 'status') = 'running';
  v_new_bag    boolean := coalesce((p_next_state ->> 'newBag')::boolean, false);
  v_reading    numeric := nullif(p_next_state ->> 'pumpReadingMl', '')::numeric;
  v_stop       boolean := jsonb_typeof(p_stop) = 'object';
  v_bag_at     timestamptz;
  v_bag_from   numeric;
  v_estimated  numeric;
  v_correction numeric;
  v_added      numeric;
  v_note       text;
  v_left       numeric;
  v_row        record;
  v_row_id     uuid;
  v_admin_id   uuid;
  v_witness    uuid;
begin
  if auth.uid() is null then
    raise exception 'Recording an infusion event requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('administer_medication') then
    raise exception 'Recording an infusion event requires the administer_medication permission.'
      using errcode = '42501';
  end if;

  -- An event is recorded when it happened. A time ahead of now accrued
  -- volume that never ran into the fluid balance.
  if p_event_time > now() + interval '5 minutes' then
    raise exception 'An infusion event is recorded when it happened, which cannot be later than now.'
      using errcode = '22023';
  end if;

  -- What an infusion event may do, and nothing else.
  if p_next_status is null
     or p_next_status not in ('active', 'onHold', 'discontinued')
     or coalesce(p_next_state ->> 'status', '') not in ('running', 'paused', 'stopped')
     or coalesce(p_administration ->> 'status', '') not in ('given', 'held')
     or coalesce(p_action ->> 'action_type', '') not in ('start', 'adjust', 'hold', 'resume', 'stop') then
    raise exception 'Not an infusion event: an infusion can only be left running, paused or stopped.'
      using errcode = '22023';
  end if;

  select * into v_order from public.medication_orders
   where id = p_order_id
     for update;
  if not found then
    raise exception 'Medication order % no longer exists.', p_order_id
      using errcode = 'P0002';
  end if;
  if coalesce(v_order.schedule ->> 'kind', '') <> 'continuous' then
    raise exception 'Medication order % is not a continuous infusion.', p_order_id
      using errcode = '22023';
  end if;
  if v_order.status::text in ('discontinued', 'completed', 'cancelled') then
    raise exception 'This infusion order has ended (%), so no further infusion events can be recorded on it.',
      initcap(v_order.status::text)
      using errcode = '22023';
  end if;
  if coalesce(cardinality(p_required_statuses), 0) > 0
     and not (v_order.status::text = any(p_required_statuses)) then
    raise exception
      'Medication order status changed to % before this action could be applied — action not applied. Refresh and try again.',
      case v_order.status::text when 'onHold' then 'On Hold' else initcap(v_order.status::text) end
      using errcode = '40001';
  end if;

  -- 1. The volume run in since it was last counted.
  v_state   := coalesce(v_order.infusion_state, '{}'::jsonb);
  v_total   := nullif(v_state ->> 'totalVolumeInfusedMl', '')::numeric;
  v_since   := nullif(v_state ->> 'runningSince', '')::timestamptz;
  v_accrued := nullif(v_state ->> 'accruedUntil', '')::timestamptz;
  v_rate    := nullif(v_state ->> 'rateMlPerHr', '')::numeric;
  v_from    := greatest(v_since, coalesce(v_accrued, v_since));
  if v_state ->> 'status' = 'running' and v_since is not null and v_rate is not null then
    if p_event_time < v_since then
      raise exception
        'This event is timed before the infusion''s current run started — check the event time.'
        using errcode = '22023';
    end if;
    v_volume := v_rate * extract(epoch from (p_event_time - v_from)) / 3600.0;
    v_total  := coalesce(v_total, 0) + v_volume;

    if v_volume < 0 then
      -- Charted late: the hourly count ran past this event. Take back what
      -- it booked after the event.
      perform set_config('app.fluid_posting', 'on', true);
      update public.fluid_records
         set status = 'cancelled'
       where medication_order_id = v_order.id
         and medication_administration_id is null
         and status = 'active'
         and covers_from >= p_event_time;
      update public.fluid_records
         set volume    = volume * extract(epoch from (p_event_time - covers_from))
                                / extract(epoch from (covers_to - covers_from)),
             covers_to = p_event_time
       where medication_order_id = v_order.id
         and medication_administration_id is null
         and status = 'active'
         and covers_from < p_event_time
         and covers_to > p_event_time;
      perform set_config('app.fluid_posting', 'off', true);
    end if;
  end if;

  -- 1b. A pump reading: what has run in from this bag is what the pump says.
  if v_reading is not null then
    v_bag_at   := nullif(v_state ->> 'bagStartedAt', '')::timestamptz;
    v_bag_from := nullif(v_state ->> 'bagStartedTotalMl', '')::numeric;
    if v_reading < 0 then
      raise exception 'A pump reading cannot be negative.'
        using errcode = '22023';
    end if;
    if v_new_bag or coalesce(v_state ->> 'status', '') not in ('running', 'paused') then
      raise exception 'A pump reading is taken from a running or paused infusion.'
        using errcode = '22023';
    end if;
    if v_bag_at is null or v_bag_from is null then
      raise exception 'This bag''s start isn''t known - record a bag change before a pump reading.'
        using errcode = '22023';
    end if;
    v_estimated  := coalesce(v_total, 0) - v_bag_from;
    v_correction := v_reading - v_estimated;
    v_total      := v_bag_from + v_reading;
    v_note := format('Pump reading %s mL from this bag; estimated %s mL; difference %s%s mL',
                     round(v_reading), round(v_estimated),
                     case when v_correction >= 0 then '+' else '' end, round(v_correction));
  end if;
  v_added := greatest(coalesce(v_volume, 0), 0) + coalesce(v_correction, 0);

  -- 2. The order's next state. Every event counts the run to its own time,
  --    so accruedUntil starts over. A new bag starts its count from here;
  --    any other event carries the bag forward.
  update public.medication_orders
     set status             = p_next_status::public.medication_order_status,
         infusion_state     = jsonb_build_object(
                                'currentRate',          p_next_state -> 'currentRate',
                                'status',               p_next_state -> 'status',
                                'pausedAtRate',         p_next_state -> 'pausedAtRate',
                                'totalVolumeInfusedMl', to_jsonb(v_total),
                                'rateMlPerHr',          case when v_running then p_next_state -> 'rateMlPerHr' end,
                                'runningSince',         case when v_running then to_jsonb(p_event_time) end,
                                'accruedUntil',         null,
                                'bagVolumeMl',          case when v_new_bag then p_next_state -> 'bagVolumeMl'
                                                             else v_state -> 'bagVolumeMl' end,
                                'bagStartedTotalMl',    case when v_new_bag then to_jsonb(coalesce(v_total, 0))
                                                             else v_state -> 'bagStartedTotalMl' end,
                                'bagStartedAt',         case when v_new_bag then to_jsonb(p_event_time)
                                                             else v_state -> 'bagStartedAt' end
                              ),
         stop_at            = case when v_stop then p_event_time else stop_at end,
         discontinued_at    = case when v_stop then p_event_time else discontinued_at end,
         discontinued_by    = case when v_stop then p_stop ->> 'discontinued_by' else discontinued_by end,
         discontinued_by_id = case when v_stop then v_uid else discontinued_by_id end,
         discontinue_reason = case when v_stop then p_stop ->> 'discontinue_reason' else discontinue_reason end,
         updated_at         = now()
   where id = v_order.id;

  -- 3. The MAR record and the trail entry. jsonb_populate_record leaves an
  --    absent column null rather than defaulted, so the defaults that matter
  --    are set here, and whose record it is comes from the order.
  -- A witness proves it with their badge and PIN (attest_witness).
  v_witness := public._consume_witness_attestation(
    nullif(p_administration ->> 'witness_attestation_id', '')::uuid, v_order.id, 'medication');
  p_administration := (p_administration - 'witness_id' - 'witness_attestation_id')
    || case when v_witness is null then '{}'::jsonb
            else jsonb_build_object('witness_id', v_witness::text) end;

  insert into public.medication_administration
  select * from jsonb_populate_record(
    null::public.medication_administration,
    p_administration || jsonb_build_object(
      'id',                  gen_random_uuid(),
      'medication_order_id', v_order.id,
      'patient_id',          v_order.patient_id,
      'encounter_id',        v_order.encounter_id,
      'medication_name',     v_order.medication_name,
      'administered_time',   coalesce(nullif(p_administration -> 'administered_time', 'null'::jsonb),
                                      to_jsonb(p_event_time)),
      'administered_by_id',  v_uid,
      'volume_ml',           case when v_added > 0 then v_added end,
      'notes',               case when v_note is null then p_administration -> 'notes'
                                  else to_jsonb(concat_ws(' • ', nullif(p_administration ->> 'notes', ''), v_note))
                             end,
      'is_amended',          false,
      'amended_by_id',       null,
      'amendment_reason',    null,
      'amended_at',          null,
      'created_at',          now()
    )
  )
  returning id into v_admin_id;

  insert into public.medication_order_actions
  select * from jsonb_populate_record(
    null::public.medication_order_actions,
    p_action || jsonb_build_object(
      'id',                  gen_random_uuid(),
      'medication_order_id', v_order.id,
      'medication_name',     v_order.medication_name,
      'performed_by_id',     v_uid,
      'performed_at',        coalesce(nullif(p_action -> 'performed_at', 'null'::jsonb),
                                      to_jsonb(p_event_time)),
      'plan_id',             null
    )
  );

  -- 4. The volume, to the fluid balance.
  if v_volume > 0 then
    perform set_config('app.fluid_posting', 'on', true);
    insert into public.fluid_records
      (patient_id, encounter_id, "timestamp", direction, category, volume, notes,
       recorded_by_id, status, medication_order_id, medication_administration_id,
       source, fluid_class, covers_from, covers_to)
    values (
      v_order.patient_id,
      v_order.encounter_id,
      p_event_time,
      'input',
      public.fluid_balance_category(v_order),
      v_volume,
      v_order.medication_name,
      v_uid,
      'active',
      v_order.id,
      v_admin_id,
      case when v_order.therapy_category = 'bloodProduct' then 'transfusion' else 'infusion' end,
      v_order.fluid_profile ->> 'fluidClass',
      v_from,
      p_event_time
    );
    perform set_config('app.fluid_posting', 'off', true);
  end if;

  -- 5. A pump reading: this bag's postings take up the difference - added
  --    onto the latest, or taken off the latest first.
  if coalesce(v_correction, 0) <> 0 then
    perform set_config('app.fluid_posting', 'on', true);
    if v_correction > 0 then
      select id into v_row_id from public.fluid_records
       where medication_order_id = v_order.id
         and status = 'active'
         and covers_from >= v_bag_at
         and covers_to <= p_event_time
       order by covers_to desc
       limit 1;
      if v_row_id is not null then
        update public.fluid_records
           set volume = volume + v_correction
         where id = v_row_id;
      elsif v_bag_at < p_event_time then
        insert into public.fluid_records
          (patient_id, encounter_id, "timestamp", direction, category, volume, notes,
           recorded_by_id, status, medication_order_id, medication_administration_id,
           source, fluid_class, covers_from, covers_to)
        values (
          v_order.patient_id,
          v_order.encounter_id,
          p_event_time,
          'input',
          public.fluid_balance_category(v_order),
          v_correction,
          v_order.medication_name,
          v_uid,
          'active',
          v_order.id,
          v_admin_id,
          case when v_order.therapy_category = 'bloodProduct' then 'transfusion' else 'infusion' end,
          v_order.fluid_profile ->> 'fluidClass',
          v_bag_at,
          p_event_time
        );
      else
        raise exception 'Nothing has run from this bag yet to check against the pump.'
          using errcode = '22023';
      end if;
    else
      v_left := -v_correction;
      for v_row in
        select id, volume from public.fluid_records
         where medication_order_id = v_order.id
           and status = 'active'
           and covers_from >= v_bag_at
           and covers_to <= p_event_time
         order by covers_to desc
      loop
        exit when v_left <= 0;
        if v_row.volume <= v_left then
          update public.fluid_records set status = 'cancelled' where id = v_row.id;
          v_left := v_left - v_row.volume;
        else
          update public.fluid_records set volume = volume - v_left where id = v_row.id;
          v_left := 0;
        end if;
      end loop;
    end if;
    perform set_config('app.fluid_posting', 'off', true);
  end if;

  return v_admin_id;
end;
$function$

;

-- ---------------------------------------------------------------------------
-- 4. Ward stock: a dose's witness is the dose's
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.administer_medication_stock(p_encounter_id uuid, p_drug_product_id uuid, p_units numeric, p_reference_id uuid DEFAULT NULL::uuid, p_witness_id uuid DEFAULT NULL::uuid, p_performed_by text DEFAULT NULL::text, p_performed_by_id uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_ward    text;
  v_item    public.stock_items;
  v_left    numeric;
  v_take    numeric;
  v_witness text;
  v_name    text;
  v_uid     uuid := auth.uid();
  v_witness_id uuid := p_witness_id;
begin
  if not public.has_permission('administer_medication') then
    raise exception 'You do not have permission to administer medication.' using errcode = '42501';
  end if;
  if p_units is null or p_units <= 0 then
    raise exception 'Nothing to take off the ward''s stock.' using errcode = '22023';
  end if;
  select coalesce(ward_id::text, ward_number) into v_ward
    from public.encounters where id = p_encounter_id;
  if not found then
    raise exception 'Encounter % was not found.', p_encounter_id using errcode = 'P0002';
  end if;
  if v_ward is null or trim(v_ward) = '' then
    raise exception 'This patient is not on a ward, so ward stock was not changed.'
      using errcode = 'P0001';
  end if;

  -- What the ward actually holds, before anything is written.
  if coalesce((select sum(quantity_on_hand)
                 from public.stock_items
                where drug_product_id = p_drug_product_id
                  and lower(trim(location)) = 'ward:' || lower(trim(v_ward))
                  and quantity_on_hand > 0
                  and (expiry_date is null or expiry_date >= current_date)), 0) < p_units then
    raise exception 'The ward holds less than % of that product in date.', trim_scale(p_units)
      using errcode = 'P0001';
  end if;

  v_left := p_units;
  -- A dose's witness is the one charted with it (record_medication_administration).
  if exists (select 1 from public.medication_administration where id = p_reference_id) then
    select public.try_uuid(witness_id) into v_witness_id
      from public.medication_administration where id = p_reference_id;
  end if;
  v_witness := public.pharmacy_check_witness(p_drug_product_id, v_witness_id);
  select name into v_name from public.profiles where id = v_uid;
  v_name := coalesce(v_name, 'Ward');

  while v_left > 0 loop
    select * into v_item from public.stock_items
     where drug_product_id = p_drug_product_id
       and lower(trim(location)) = 'ward:' || lower(trim(v_ward))
       and quantity_on_hand > 0
       and (expiry_date is null or expiry_date >= current_date)
     order by expiry_date nulls last, batch_number
     limit 1
     for update;
    v_take := least(v_left, v_item.quantity_on_hand);

    insert into public.stock_movements
      (stock_item_id, kind, quantity, reference_id, performed_by, performed_by_id, reason, witness_id, witness_name)
    values
      (v_item.id, 'administer', -v_take, p_reference_id, v_name,
       v_uid, 'Given to a patient',
       case when v_witness is null then null else v_witness_id end, v_witness);

    v_left := v_left - v_take;
  end loop;
end;
$function$

;

-- ---------------------------------------------------------------------------
-- 5. Prescribing in one transaction
-- ---------------------------------------------------------------------------
create or replace function public.prescribe_medication_order(
  p_plan_id     uuid,
  p_order       jsonb,
  p_occurrences jsonb default '[]'::jsonb,
  p_reason      text default null
)
returns uuid
language plpgsql
set search_path = public
as $$
declare
  v_plan public.plans;
  v_id   uuid;
  v_occ  jsonb;
  v_now  timestamptz := now();
begin
  if auth.uid() is null then
    raise exception 'Sign in to prescribe.' using errcode = '42501';
  end if;
  select * into v_plan from public.plans where id = p_plan_id;
  if not found then
    raise exception 'That plan no longer exists.' using errcode = 'P0002';
  end if;
  if v_plan.status::text not in ('active', 'draft') then
    raise exception 'This plan is %. Reopen it to add orders to it.', v_plan.status using errcode = 'P0001';
  end if;

  insert into public.medication_orders
  select * from jsonb_populate_record(
    null::public.medication_orders,
    p_order || jsonb_build_object(
      'id',               gen_random_uuid(),
      'plan_id',          v_plan.id,
      'patient_id',       v_plan.patient_id,
      'encounter_id',     v_plan.encounter_id,
      'prescribed_by_id', auth.uid(),
      'created_at',       v_now,
      'updated_at',       v_now))
  returning id into v_id;

  for v_occ in select * from jsonb_array_elements(coalesce(p_occurrences, '[]'::jsonb))
  loop
    insert into public.medication_occurrences
    select * from jsonb_populate_record(
      null::public.medication_occurrences,
      (v_occ - 'id') || jsonb_build_object(
        'id',                  gen_random_uuid(),
        'medication_order_id', v_id,
        'patient_id',          v_plan.patient_id,
        'encounter_id',        v_plan.encounter_id,
        'created_at',          v_now))
    on conflict (medication_order_id, scheduled_date_time) do nothing;
  end loop;

  insert into public.medication_order_actions
    (medication_order_id, medication_name, action_type, performed_by_id, performed_at, reason, plan_id)
  values (v_id, coalesce(p_order ->> 'medication_name', 'Medication'), 'add', auth.uid()::text, v_now,
          coalesce(nullif(btrim(p_reason), ''), 'Initial prescription activated'), v_plan.id);
  return v_id;
end;
$$;

comment on function public.prescribe_medication_order(uuid, jsonb, jsonb, text) is
  'A new medication order, its doses and its trail entry, in one transaction, on the plan''s patient and encounter.';

revoke execute on function public.prescribe_medication_order(uuid, jsonb, jsonb, text) from public, anon;
grant execute on function public.prescribe_medication_order(uuid, jsonb, jsonb, text) to authenticated, service_role;
