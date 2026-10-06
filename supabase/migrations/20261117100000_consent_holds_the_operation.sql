-- Migration: 20261117100000_consent_holds_the_operation.sql
-- Description: An operation or a procedure does not go ahead without
-- consent.
--
-- 1. What covers an order.
--
--    consent_coverage(action) looks at the encounter's consents that are for
--    the order: linked to it, or a series consent of its kind (a surgery or
--    amputation consent for an operation, a procedure consent for a
--    procedure) that covers repeat operations. The latest of them decides:
--    given, refused, an emergency override - and a given consent that a
--    withdrawal took back is withdrawn. Nothing at all is none.
--
--    A consent recorded without linking it to the order, and not a series
--    consent, covers nothing: a consent for the laparotomy is not a consent
--    for the amputation two days later.
--
-- 2. Where it holds.
--
--    An operation is held at pre-op check-in and at wheels-in (status
--    preOpCheckedIn or inProgress, from any earlier stage, and from pre-op
--    holding into theatre, so a consent withdrawn in holding is caught). A
--    stage taken back - out of recovery into theatre, out of theatre into
--    holding - is a correction, not a new operation, and is not held.
--
--    A procedure is held when it is marked performed or completed.
--
--    Scheduling, calling, cancelling and postponing are never held: a list
--    is built before consent is taken.
--
--    Only signed-in users are held (auth.uid()); migrations and the service
--    role are not, as with every guard on actions.
--
-- 3. An emergency override lets it go ahead at once (decided 2026-10-04).
--
--    A second doctor confirms it afterwards. The encounter's attending is
--    told; when the attending recorded it, or there is none, everyone who
--    may confirm one is. Confirming it clears those notifications.
--    hospital_settings.consent_override_confirm_hours (24 by default) is how
--    long before an unconfirmed override is shown overdue.
--
-- DATABASE IMPACT
--   column consents.seq                    new; identity, the recording order
--   func   consent_coverage(uuid)         new; security definer, stable;
--                                         revoked from anon
--   func   guard_consent_on_actions()     new; trigger
--   trig   actions_guard_consent          new; before insert or update of
--                                         status on actions
--   func   notify_consent_override()      new; trigger, security definer
--   trig   consents_notify_override       new; after insert on consents
--   func   cosign_emergency_consent       replaced: also clears the
--                                         notifications it raised
--   column hospital_settings.consent_override_confirm_hours  new, default 24
--   func   set_consent_override_confirm_hours(int)  new; configure_facility
--   breaking  YES, by design: a surgery or procedure without consent can no
--             longer be checked in, taken to theatre, or marked done. The
--             app opens the consent sheet first.

-- ---------------------------------------------------------------------------
-- 1. What covers an order
--
-- The latest consent decides, and "latest" has to be exact: two recorded in
-- one transaction share now(). seq is the order they were recorded in.
-- ---------------------------------------------------------------------------
alter table public.consents
  add column if not exists seq bigint generated always as identity;

comment on column public.consents.seq is
  'The order consents were recorded in; the latest for an order decides it.';

create or replace function public.consent_coverage(p_action_id uuid)
returns table (coverage text, consent_id uuid, reference text)
language sql
stable
security definer
set search_path = public
as $$
  with a as (
    select id, encounter_id, category::text as category
      from public.actions
     where id = p_action_id
  ),
  latest as (
    select c.*
      from public.consents c, a
     where c.encounter_id = a.encounter_id
       and c.outcome in ('given', 'refused', 'emergency_no_consent')
       and (
         a.id = any (c.action_ids)
         or (c.covers_series
             and c.outcome = 'given'
             and c.kind = any (case a.category
                   when 'surgery'   then array['surgery', 'amputation']
                   when 'procedure' then array['procedure']
                   else array[]::text[]
                 end))
       )
     order by c.seq desc
     limit 1
  )
  select
    case
      when l.id is null then 'none'
      when exists (select 1 from public.consents w where w.withdraws_id = l.id)
        then 'withdrawn'
      when l.outcome = 'given' then 'given'
      when l.outcome = 'refused' then 'refused'
      else 'emergency'
    end,
    l.id,
    l.reference
  from (select 1) as one
  left join latest l on true;
$$;

comment on function public.consent_coverage(uuid) is
  'Where an order stands for consent: none, given, emergency, refused or '
  'withdrawn, and the consent that decides it. The latest consent linked to '
  'the order, or series consent of its kind, decides.';

revoke execute on function public.consent_coverage(uuid) from public, anon;
grant execute on function public.consent_coverage(uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. The guard
-- ---------------------------------------------------------------------------
create or replace function public.guard_consent_on_actions()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_old       text := case when tg_op = 'UPDATE' then old.status end;
  v_held      boolean := false;
  v_coverage  text;
  v_reference text;
  v_what      text;
begin
  if auth.uid() is null then
    return new;
  end if;
  if tg_op = 'UPDATE' and new.status is not distinct from old.status then
    return new;
  end if;

  if new.category = 'surgery' then
    v_held := new.status in ('preOpCheckedIn', 'inProgress')
      and coalesce(v_old, '') not in ('inProgress', 'postOpRecovery', 'completed');
    v_what := 'this operation';
  elsif new.category = 'procedure' then
    v_held := new.status in ('performed', 'completed')
      and coalesce(v_old, '') not in ('performed', 'completed');
    v_what := 'this procedure';
  end if;
  if not v_held then
    return new;
  end if;

  -- An order inserted already past the hold is not there yet for
  -- consent_coverage to find; nothing can be linked to it, so only a
  -- series consent of its kind covers it.
  if tg_op = 'INSERT' then
    select case
             when c.id is null then 'none'
             when exists (select 1 from public.consents w where w.withdraws_id = c.id)
               then 'withdrawn'
             else 'given'
           end,
           c.reference
      into v_coverage, v_reference
      from (select 1) one
      left join lateral (
        select * from public.consents s
         where s.encounter_id = new.encounter_id
           and s.covers_series and s.outcome = 'given'
           and s.kind = any (case new.category::text
                 when 'surgery' then array['surgery', 'amputation']
                 else array['procedure'] end)
         order by s.seq desc
         limit 1
      ) c on true;
  else
    select cc.coverage, cc.reference into v_coverage, v_reference
      from public.consent_coverage(new.id) cc;
  end if;

  if v_coverage in ('given', 'emergency') then
    return new;
  end if;
  raise exception '%', case v_coverage
    when 'refused' then
      format('The patient refused %s (%s). If they have changed their mind, take consent again.',
             v_what, v_reference)
    when 'withdrawn' then
      format('Consent for %s was withdrawn (%s). Ask again and record it.',
             v_what, v_reference)
    else
      format('No consent is recorded for %s. Take consent, or record an emergency override.',
             v_what)
  end using errcode = 'P0001';
end;
$$;

comment on function public.guard_consent_on_actions() is
  'Holds an operation at pre-op check-in and wheels-in, and a procedure when '
  'it is marked done, until consent_coverage allows it.';

drop trigger if exists actions_guard_consent on public.actions;
create trigger actions_guard_consent
  before insert or update of status on public.actions
  for each row execute function public.guard_consent_on_actions();

-- ---------------------------------------------------------------------------
-- 3. How long an override may wait for its second doctor
-- ---------------------------------------------------------------------------
alter table public.hospital_settings
  add column if not exists consent_override_confirm_hours int not null default 24
  check (consent_override_confirm_hours between 1 and 168);

comment on column public.hospital_settings.consent_override_confirm_hours is
  'Hours after which an emergency override not yet confirmed by a second '
  'doctor is shown overdue.';

create or replace function public.set_consent_override_confirm_hours(p_hours int)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in to change this setting.' using errcode = '42501';
  end if;
  if not public.has_permission('configure_facility') then
    raise exception 'Changing this is for whoever configures the facility.'
      using errcode = '42501';
  end if;
  if p_hours is null or p_hours not between 1 and 168 then
    raise exception 'Between 1 and 168 hours.' using errcode = '22023';
  end if;
  update public.hospital_settings
     set consent_override_confirm_hours = p_hours,
         updated_at = now(),
         updated_by = auth.uid()
   where id;
end;
$$;

revoke execute on function public.set_consent_override_confirm_hours(int) from public, anon;
grant execute on function public.set_consent_override_confirm_hours(int) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Telling the second doctor
-- ---------------------------------------------------------------------------
create or replace function public.notify_consent_override()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_attending uuid;
  v_patient   text;
  v_to        uuid[];
begin
  if new.outcome <> 'emergency_no_consent' then
    return null;
  end if;
  select attending_id into v_attending from public.encounters where id = new.encounter_id;
  v_to := case
    when v_attending is not null and v_attending <> new.obtained_by then array[v_attending]
    else public.users_with_permission('cosign_emergency_consent')
  end;
  select name into v_patient from public.patients where id = new.patient_id;
  perform public.notify_users(
    p_recipients    => v_to,
    p_category      => 'consent_override',
    p_severity      => 'warning',
    p_title         => 'Confirm an emergency override: ' || coalesce(v_patient, 'a patient'),
    p_body          => new.procedure_description || ', without consent, by '
                       || coalesce(new.obtained_by_name, 'a doctor') || '. '
                       || new.emergency_reason,
    p_dedupe_suffix => new.id::text,
    p_patient_id    => new.patient_id,
    p_encounter_id  => new.encounter_id,
    p_source_table  => 'consents',
    p_source_id     => new.id,
    p_action_route  => '/encounters/' || new.encounter_id::text
  );
  return null;
end;
$$;

revoke execute on function public.notify_consent_override() from public, anon;

drop trigger if exists consents_notify_override on public.consents;
create trigger consents_notify_override
  after insert on public.consents
  for each row execute function public.notify_consent_override();

-- As 20261116100000, and the notifications it raised are read once it is
-- confirmed, by whoever confirmed it.
create or replace function public.cosign_emergency_consent(p_consent_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid  uuid := auth.uid();
  v_row  public.consents%rowtype;
  v_name text;
begin
  if v_uid is null then
    raise exception 'Sign in to confirm an emergency override.' using errcode = '42501';
  end if;
  if not public.has_permission('cosign_emergency_consent') then
    raise exception 'Your role may not confirm an emergency override.' using errcode = '42501';
  end if;
  select * into v_row from public.consents where id = p_consent_id for update;
  if not found then
    raise exception 'The override was not found.' using errcode = 'P0002';
  end if;
  if v_row.outcome <> 'emergency_no_consent' then
    raise exception 'Only an emergency override is confirmed by a second doctor.'
      using errcode = 'P0001';
  end if;
  if v_row.cosigned_by is not null then
    raise exception 'This override has already been confirmed.' using errcode = 'P0001';
  end if;
  if v_row.obtained_by = v_uid then
    raise exception 'A second doctor confirms the override, not the one who recorded it.'
      using errcode = 'P0001';
  end if;
  select name into v_name from public.profiles where id = v_uid;
  update public.consents
     set cosigned_by = v_uid, cosigned_by_name = v_name, cosigned_at = now()
   where id = p_consent_id;
  update public.notifications
     set read_at = now()
   where category = 'consent_override'
     and source_id = p_consent_id
     and read_at is null;
end;
$$;

revoke execute on function public.cosign_emergency_consent(uuid) from public, anon;
grant execute on function public.cosign_emergency_consent(uuid) to authenticated, service_role;
