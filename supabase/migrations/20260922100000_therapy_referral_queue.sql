-- Migration: 20260922100000_therapy_referral_queue.sql
-- Description: Make a physiotherapy or MHPSS referral a thing the hospital can
-- actually receive, without inventing a referral table to receive it in.
--
-- A referral is an order. It is raised from an encounter, inside a plan, by a
-- clinician, with a reason and a priority -- which is precisely what
-- public.actions already models, and what ConsultationActionOrder already
-- writes. There has in fact been an orphaned physiotherapy referral in this
-- system since the stump order set shipped: clinical_plan_templates.dart
-- emitted one, and no screen could raise one by hand or answer one. This
-- closes that loop from the database side.
--
-- Deliberately NOT created: a therapy_referrals table. A thirteenth order
-- table would fork the orders tab, the timeline, the disposition-present check
-- and the action trail, all of which iterate ClinicalAction -- and it would
-- orphan the referrals the template has already written.
--
-- DATABASE IMPACT
--   table public.actions            no schema change; one new partial index
--   fn    notify_on_action_lifecycle  create or replace, additive branch
--   RLS                             unchanged
--   data migration                  none
--   breaking                        no

-- ---------------------------------------------------------------------------
-- 1. The queue index
--
-- `specialty` lives in details jsonb as free text, so 'Physiotherapy',
-- 'physiotherapy' and 'Physio' would silently split one queue into three. The
-- client side of that fix is making the dropdown the only writer and giving
-- the two disciplines stable wire values (see ConsultSpecialty). This is the
-- server side: the index the portal's counts read.
--
-- Lowercased in the predicate so a row written before the dropdown was the
-- only writer is still found.
-- ---------------------------------------------------------------------------
create index if not exists actions_discipline_referral_idx
  on public.actions (created_at desc)
  where category = 'consultation'
    and lower(details->>'specialty') in ('physiotherapy', 'mhpss');

comment on index public.actions_discipline_referral_idx is
  'The physiotherapy and MHPSS referral queues. Named for the worklists it '
  'drives, per the convention in 20260916300000_pathway_episodes.sql.';

-- ---------------------------------------------------------------------------
-- 2. Tell the discipline a referral has arrived
--
-- Replaces notify_on_action_lifecycle() from
-- 20260909140000_canonical_encounter_deep_links.sql. The laboratory and
-- radiology behaviour below is carried over verbatim; the consultation branch
-- is the only addition.
--
-- Note the action_route: it points at the encounter chart, not at a discipline
-- portal, because those portals do not exist yet. A stored route that 404s is
-- worse than one that merely lands a step away from the queue. Phase 3 and
-- Phase 7 repoint this as each portal ships.
-- ---------------------------------------------------------------------------
create or replace function public.notify_on_action_lifecycle()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient  text;
  v_label    text;
  v_perm     text;
  v_orderer  uuid;
  v_severity text;
  v_old      text;
  v_new      text;
  v_spec     text;
begin
  if new.category not in ('laboratory', 'radiology', 'consultation') then
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;
  v_patient := coalesce(v_patient, 'a patient');

  v_severity := case
    when new.priority in ('stat', 'emergency', 'urgent') then 'warning'
    else 'info'
  end;

  -- -------------------------------------------------------------------------
  -- Consultation: only the two disciplines that have a caseload to queue into.
  -- Every other consult specialty is a conversation between clinicians and has
  -- never generated an inbox entry; widening that here would spam the whole
  -- medical staff on the day this deploys.
  -- -------------------------------------------------------------------------
  if new.category = 'consultation' then
    if tg_op <> 'INSERT' then
      return new;
    end if;

    v_spec := lower(coalesce(new.details->>'specialty', ''));

    if v_spec = 'physiotherapy' then
      v_label := 'Physiotherapy';
      v_perm  := 'record_physio_session';
    elsif v_spec = 'mhpss' then
      v_label := 'MHPSS';
      v_perm  := 'record_mhpss_session';
    else
      return new;
    end if;

    perform public.notify_users(
      p_recipients    => public.users_with_permission(v_perm),
      p_category      => 'therapy_referral',
      p_severity      => v_severity,
      p_title         => v_label || ' referral: ' || v_patient,
      p_body          => coalesce(new.description, new.title)
                         || ' - ' || new.priority::text || ' priority.',
      p_dedupe_suffix => new.id::text,
      p_patient_id    => new.patient_id,
      p_encounter_id  => new.encounter_id,
      p_source_table  => 'actions',
      p_source_id     => new.id,
      p_action_route  => '/encounters/' || new.encounter_id::text
    );
    return new;
  end if;

  if new.category = 'laboratory' then
    v_label := 'Lab';
    v_perm  := 'enter_lab_results';
  else
    v_label := 'Imaging';
    v_perm  := 'upload_imaging';
  end if;

  -- A. Order placed -> whoever fulfils that department's work.
  if tg_op = 'INSERT' then
    perform public.notify_users(
      p_recipients    => public.users_with_permission(v_perm),
      p_category      => case new.category
                           when 'laboratory' then 'lab_order'
                           else 'radiology_order'
                         end,
      p_severity      => v_severity,
      p_title         => v_label || ' request: ' || new.title,
      p_body          => 'For ' || v_patient || ' - ' || new.priority::text || ' priority.',
      p_dedupe_suffix => new.id::text,
      p_patient_id    => new.patient_id,
      p_encounter_id  => new.encounter_id,
      p_source_table  => 'actions',
      p_source_id     => new.id,
      p_action_route  => case new.category
                           when 'laboratory' then '/lab-portal'
                           else '/radiology-portal'
                         end
    );
    return new;
  end if;

  -- B. Result posted -> the clinician who ordered it.
  v_old := lower(coalesce(old.status, ''));
  v_new := lower(coalesce(new.status, ''));

  if v_new in ('completed', 'reported', 'reviewed') and v_old <> v_new then
    v_orderer := public.try_uuid(new.requested_by_id);
    if v_orderer is null then
      return new;
    end if;

    perform public.notify_users(
      p_recipients    => array[v_orderer],
      p_category      => case new.category
                           when 'laboratory' then 'lab_result'
                           else 'radiology_result'
                         end,
      p_severity      => v_severity,
      p_title         => v_label || ' result ready: ' || new.title,
      p_body          => v_patient || ' - ' || new.title || ' is ' || v_new || '.',
      p_dedupe_suffix => new.id::text,
      p_patient_id    => new.patient_id,
      p_encounter_id  => new.encounter_id,
      p_source_table  => 'actions',
      p_source_id     => new.id,
      p_action_route  => '/encounters/' || new.encounter_id::text
    );
  end if;

  return new;
end;
$$;
