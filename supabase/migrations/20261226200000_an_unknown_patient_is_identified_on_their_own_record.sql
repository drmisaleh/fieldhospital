-- An unknown patient is identified on their own record, after a second
-- person has checked it.
--
-- Until now the only way to give an unknown patient their name was the MCI
-- merge dialog: register a new, empty patient and merge the treated record
-- into it. The record holding the care became the tombstone and its MRN -
-- already on tubes, blood units and the band - was retired. Nothing wrote
-- identified_at / identified_by_id.
--
-- Now, when the person has no record in this hospital:
--
--   propose_patient_identity   anyone who may edit patients enters who the
--                              patient is and how that is known; the record
--                              shows "awaiting a second check"
--   confirm_patient_identity   a different person, holding merge_patient,
--                              confirms: the same record takes the name,
--                              keeps its MRN, its alias is retired (still
--                              resolvable) and it joins the directory
--   reject_patient_identity    the checker rejects (optionally marking the
--                              identity disputed), or the proposer withdraws
--
-- When the person already has a record, that is a merge (step 3).
--
-- patients.identity_status says where a record is: unidentified, suspected
-- (step 6), verification_pending, confirmed, disputed. Null for a patient
-- registered by name.
--
-- The app writes whole patient rows, so a stale edit form could put an
-- identified patient back to unknown. patients_identity_guard keeps the
-- identity fields as they were on any update made by a user directly, and
-- refuses to rename an unknown patient outside identification. The
-- functions run as the owner and are not held back.

-- ---------------------------------------------------------------------------
-- Status
-- ---------------------------------------------------------------------------

alter table public.patients
  add column if not exists identity_status text;

alter table public.patients
  drop constraint if exists patients_identity_status_check;
alter table public.patients
  add constraint patients_identity_status_check
  check (identity_status in ('unidentified', 'suspected', 'verification_pending', 'confirmed', 'disputed'));

update public.patients
   set identity_status = case when is_unidentified then 'unidentified' else 'confirmed' end
 where identity_status is null
   and (is_unidentified or identified_at is not null);

-- Unknown exactly while the status is short of confirmed. A merged record
-- keeps whatever it had when it was merged.
alter table public.patients
  drop constraint if exists patients_identity_status_matches;
alter table public.patients
  add constraint patients_identity_status_matches
  check (
    is_merged
    or (identity_status is null and not is_unidentified)
    or (identity_status is not null and is_unidentified = (identity_status <> 'confirmed'))
  );

-- A person identified in place may carry no ID document; the record then
-- has no national ID, as it had none while unknown.
alter table public.patients
  drop constraint if exists patients_national_id_check;
alter table public.patients
  add constraint patients_national_id_check
  check (
    is_unidentified is true
    or is_merged is true
    or created_via_rapid_intake is true
    or identity_status = 'confirmed'
    or (national_id is not null and trim(national_id) <> '')
  );

create or replace function public.patients_identity_defaults()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.is_unidentified and new.identity_status is null then
    new.identity_status := 'unidentified';
  end if;
  return new;
end;
$$;

drop trigger if exists patients_identity_defaults on public.patients;
create trigger patients_identity_defaults
  before insert on public.patients
  for each row execute function public.patients_identity_defaults();

create or replace function public.patients_identity_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- The identification, merge and registration functions run as the owner.
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;

  if old.is_unidentified and not old.is_merged
     and (new.name is distinct from old.name
          or nullif(trim(coalesce(new.national_id, '')), '') is distinct from nullif(trim(coalesce(old.national_id, '')), '')) then
    raise exception
      'An unidentified patient is named by identifying them, not by editing the record'
      using errcode = '42501';
  end if;

  -- Kept as they were: a whole-row update from an older copy must not undo
  -- an identification or a merge.
  new.is_unidentified := old.is_unidentified;
  new.identity_status := old.identity_status;
  new.identified_at := old.identified_at;
  new.identified_by_id := old.identified_by_id;
  new.is_merged := old.is_merged;
  new.merged_into_id := old.merged_into_id;
  new.merged_at := old.merged_at;
  new.merged_by_id := old.merged_by_id;
  new.merge_notes := old.merge_notes;
  return new;
end;
$$;

drop trigger if exists patients_identity_guard on public.patients;
create trigger patients_identity_guard
  before update on public.patients
  for each row execute function public.patients_identity_guard();

-- ---------------------------------------------------------------------------
-- Proposals
-- ---------------------------------------------------------------------------

create table if not exists public.patient_identity_proposals (
  id                uuid primary key default gen_random_uuid(),
  patient_id        uuid not null references public.patients (id),
  name              text not null check (trim(name) <> ''),
  date_of_birth     date not null,
  dob_is_estimated  boolean not null default false,
  gender            public.gender not null,
  national_id       text,
  phone_numbers     text[] not null default '{}',
  source            text not null check (source in ('patient', 'relative', 'document', 'authority', 'other')),
  evidence          text not null check (trim(evidence) <> ''),
  status            text not null default 'pending'
                    check (status in ('pending', 'confirmed', 'rejected', 'withdrawn')),
  proposed_by       uuid not null references auth.users (id),
  proposed_by_name  text not null,
  proposed_at       timestamptz not null default now(),
  decided_by        uuid references auth.users (id),
  decided_by_name   text,
  decided_at        timestamptz,
  decision_note     text
);

comment on table public.patient_identity_proposals is
  'Who an unknown patient is said to be, and how that is known; confirmed '
  'by a second person (confirm_patient_identity) or rejected. Written only '
  'by the identification functions.';

create unique index if not exists patient_identity_proposals_one_pending
  on public.patient_identity_proposals (patient_id) where status = 'pending';
create index if not exists patient_identity_proposals_patient_idx
  on public.patient_identity_proposals (patient_id);

alter table public.patient_identity_proposals enable row level security;

drop policy if exists patient_identity_proposals_select on public.patient_identity_proposals;
create policy patient_identity_proposals_select on public.patient_identity_proposals
  for select to authenticated
  using (exists (select 1 from public.patients p where p.id = patient_id));

revoke all on public.patient_identity_proposals from anon;
revoke insert, update, delete on public.patient_identity_proposals from authenticated;
grant select on public.patient_identity_proposals to authenticated;

-- ---------------------------------------------------------------------------
-- Helpers (the database's own)
-- ---------------------------------------------------------------------------

create or replace function public.identity_actor_name()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (select coalesce(p.name, u.raw_user_meta_data->>'full_name', u.email)
       from auth.users u left join public.profiles p on p.id = u.id
      where u.id = auth.uid()),
    'Staff');
$$;

-- Refuses a national ID another live record already holds: that person has
-- a record, and the right action is a merge into it.
create or replace function public.identity_refuse_known_national_id(p_patient_id uuid, p_national_id text)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_mrn text;
  v_name text;
begin
  if nullif(trim(coalesce(p_national_id, '')), '') is null then
    return;
  end if;
  select mrn, name into v_mrn, v_name
    from public.patients
   where id <> p_patient_id
     and not is_merged
     and upper(trim(national_id)) = upper(trim(p_national_id))
   limit 1;
  if found then
    raise exception
      'National ID % belongs to MRN % (%). This person already has a record: merge into it instead.',
      trim(p_national_id), v_mrn, v_name
      using errcode = '23505';
  end if;
end;
$$;

create or replace function public.identity_audit(p_patient_id uuid, p_action text, p_reason text, p_changes jsonb)
returns void
language sql
security definer
set search_path = public
as $$
  insert into public.audit_events (entity_type, entity_id, event_id, occurred_at, user_id, user_name, action, reason, changes)
  values ('patient', p_patient_id::text, gen_random_uuid()::text, now(),
          coalesce(auth.uid()::text, ''), public.identity_actor_name(), p_action, p_reason, p_changes);
$$;

revoke execute on function public.identity_actor_name() from public, anon, authenticated;
revoke execute on function public.identity_refuse_known_national_id(uuid, text) from public, anon, authenticated;
revoke execute on function public.identity_audit(uuid, text, text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- propose_patient_identity
-- ---------------------------------------------------------------------------

create or replace function public.propose_patient_identity(
  p_patient_id       uuid,
  p_name             text,
  p_date_of_birth    date,
  p_dob_is_estimated boolean,
  p_gender           text,
  p_national_id      text,
  p_phone_numbers    text[],
  p_source           text,
  p_evidence         text
) returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient  record;
  v_gender   public.gender;
  v_id       uuid;
begin
  if not public.has_permission('edit_encounter') then
    raise exception 'Permission denied: identifying a patient requires the edit_encounter permission'
      using errcode = '42501';
  end if;

  select * into v_patient from public.patients where id = p_patient_id for update;
  if not found then
    raise exception 'Patient % not found', p_patient_id using errcode = 'P0002';
  end if;
  if v_patient.is_merged then
    raise exception 'This record was merged into another; identify the surviving record'
      using errcode = '55000';
  end if;
  if not v_patient.is_unidentified then
    raise exception 'This patient is already identified' using errcode = '55000';
  end if;
  if v_patient.identity_status = 'verification_pending' then
    raise exception 'An identity for this patient is already awaiting a second check'
      using errcode = '55000';
  end if;

  if nullif(trim(coalesce(p_name, '')), '') is null then
    raise exception 'A name is required' using errcode = '22023';
  end if;
  if p_date_of_birth is null or p_date_of_birth > current_date then
    raise exception 'A date of birth no later than today is required' using errcode = '22023';
  end if;
  v_gender := public.gender_from_text(p_gender);
  if v_gender is null then
    raise exception 'Unknown gender %; expected one of %', p_gender, enum_range(null::public.gender)
      using errcode = '22P02';
  end if;
  if nullif(trim(coalesce(p_evidence, '')), '') is null then
    raise exception 'Say how this identity is known' using errcode = '22023';
  end if;

  perform public.identity_refuse_known_national_id(p_patient_id, p_national_id);

  insert into public.patient_identity_proposals (
    patient_id, name, date_of_birth, dob_is_estimated, gender, national_id,
    phone_numbers, source, evidence, proposed_by, proposed_by_name
  ) values (
    p_patient_id, trim(p_name), p_date_of_birth, coalesce(p_dob_is_estimated, false), v_gender,
    nullif(trim(coalesce(p_national_id, '')), ''),
    coalesce(array(select trim(x) from unnest(p_phone_numbers) x where trim(x) <> ''), '{}'),
    p_source, trim(p_evidence), auth.uid(), public.identity_actor_name()
  ) returning id into v_id;

  update public.patients
     set identity_status = 'verification_pending'
   where id = p_patient_id;

  perform public.identity_audit(p_patient_id, 'patient_identity_proposed', trim(p_evidence),
    jsonb_build_object('proposal_id', v_id, 'name', trim(p_name), 'source', p_source));

  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- confirm_patient_identity
-- ---------------------------------------------------------------------------

create or replace function public.confirm_patient_identity(
  p_proposal_id uuid,
  p_note        text default null
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_prop    record;
  v_patient record;
begin
  if not public.has_permission('merge_patient') then
    raise exception 'Permission denied: confirming an identity requires the merge_patient permission'
      using errcode = '42501';
  end if;

  select * into v_prop from public.patient_identity_proposals where id = p_proposal_id for update;
  if not found then
    raise exception 'Identity proposal % not found', p_proposal_id using errcode = 'P0002';
  end if;
  if v_prop.status <> 'pending' then
    raise exception 'This identity was already %', v_prop.status using errcode = '55000';
  end if;
  if v_prop.proposed_by = auth.uid() then
    raise exception 'An identity is confirmed by a second person, not by the one who entered it'
      using errcode = '42501';
  end if;

  select * into v_patient from public.patients where id = v_prop.patient_id for update;
  if v_patient.is_merged or not v_patient.is_unidentified then
    raise exception 'This patient is no longer awaiting identification' using errcode = '55000';
  end if;

  perform public.identity_refuse_known_national_id(v_patient.id, v_prop.national_id);

  update public.patients
     set name = v_prop.name,
         date_of_birth = v_prop.date_of_birth,
         dob_is_estimated = v_prop.dob_is_estimated,
         gender = v_prop.gender,
         national_id = coalesce(v_prop.national_id, national_id),
         phone_numbers = array(select distinct unnest(phone_numbers || v_prop.phone_numbers)),
         is_unidentified = false,
         identity_status = 'confirmed',
         identified_at = now(),
         identified_by_id = auth.uid(),
         -- Known now: the routine directory shows them, so they are found
         -- rather than registered a second time.
         created_via_rapid_intake = false
   where id = v_patient.id;

  -- The alias is no longer their name, but still finds them.
  update public.patient_identifiers
     set retired_at = now()
   where patient_id = v_patient.id and kind = 'alias' and retired_at is null;

  update public.patient_identity_proposals
     set status = 'confirmed',
         decided_by = auth.uid(),
         decided_by_name = public.identity_actor_name(),
         decided_at = now(),
         decision_note = nullif(trim(coalesce(p_note, '')), '')
   where id = p_proposal_id;

  perform public.identity_audit(v_patient.id, 'patient_identified', nullif(trim(coalesce(p_note, '')), ''),
    jsonb_build_object('proposal_id', p_proposal_id,
                       'previous_name', v_patient.name, 'name', v_prop.name,
                       'proposed_by', v_prop.proposed_by, 'source', v_prop.source));

  return jsonb_build_object('patient_id', v_patient.id, 'name', v_prop.name, 'mrn', v_patient.mrn);
end;
$$;

-- ---------------------------------------------------------------------------
-- reject_patient_identity
-- ---------------------------------------------------------------------------

create or replace function public.reject_patient_identity(
  p_proposal_id uuid,
  p_reason      text,
  p_disputed    boolean default false
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_prop     record;
  v_withdraw boolean;
begin
  select * into v_prop from public.patient_identity_proposals where id = p_proposal_id for update;
  if not found then
    raise exception 'Identity proposal % not found', p_proposal_id using errcode = 'P0002';
  end if;

  v_withdraw := v_prop.proposed_by = auth.uid();
  if not (v_withdraw or public.has_permission('merge_patient')) then
    raise exception 'Permission denied: rejecting an identity requires the merge_patient permission'
      using errcode = '42501';
  end if;
  if v_prop.status <> 'pending' then
    raise exception 'This identity was already %', v_prop.status using errcode = '55000';
  end if;
  if nullif(trim(coalesce(p_reason, '')), '') is null then
    raise exception 'A reason is required' using errcode = '22023';
  end if;

  update public.patient_identity_proposals
     set status = case when v_withdraw then 'withdrawn' else 'rejected' end,
         decided_by = auth.uid(),
         decided_by_name = public.identity_actor_name(),
         decided_at = now(),
         decision_note = trim(p_reason)
   where id = p_proposal_id;

  update public.patients
     set identity_status = case when coalesce(p_disputed, false) then 'disputed' else 'unidentified' end
   where id = v_prop.patient_id
     and identity_status = 'verification_pending';

  perform public.identity_audit(v_prop.patient_id,
    case when v_withdraw then 'patient_identity_withdrawn' else 'patient_identity_rejected' end,
    trim(p_reason),
    jsonb_build_object('proposal_id', p_proposal_id, 'name', v_prop.name, 'disputed', coalesce(p_disputed, false)));
end;
$$;

revoke execute on function public.propose_patient_identity(uuid, text, date, boolean, text, text, text[], text, text) from public, anon;
revoke execute on function public.confirm_patient_identity(uuid, text) from public, anon;
revoke execute on function public.reject_patient_identity(uuid, text, boolean) from public, anon;
grant execute on function public.propose_patient_identity(uuid, text, date, boolean, text, text, text[], text, text) to authenticated;
grant execute on function public.confirm_patient_identity(uuid, text) to authenticated;
grant execute on function public.reject_patient_identity(uuid, text, boolean) to authenticated;

notify pgrst, 'reload schema';
