-- Migration: 20261230300000_a_patient_has_one_blood_group.sql
-- Description: the patient's blood group is one record, set once and changed
-- only with a reason.
--
-- patients.blood_group is the group the whole app shows: chart headers, the
-- theatre list, printouts, the antenatal record. Until now every grouping the
-- laboratory recorded rewrote it (20261031100000), and a disagreeing one
-- cleared it. That made the group on the chart whatever the latest tube said.
--
-- Now:
--
--   - The first grouping sets the group. Later groupings are still recorded
--     (they are the second sample the transfusion rule needs) but never
--     change it. One that disagrees marks the group disputed
--     (blood_group_disputed_at) and alerts the blood bank, as before; the
--     group stays visible, flagged, rather than vanishing from the header.
--   - change_patient_blood_group is the only way to change it, and it needs a
--     reason. The new group must be one a grouping on record found, so a
--     change is always backed by a specimen. The groupings that disagree with
--     it are voided with the same reason: a mislabelled tube no longer blocks
--     the patient's confirmed group for ever. Clearing a group (one carried
--     over from before groupings were recorded, say) needs a reason too.
--   - Every change is kept in patient_blood_group_changes: from, to, why,
--     who, when.
--
-- patient_confirmed_group (two agreeing samples, what transfusion checks)
-- ignores voided groupings. Nothing else about it changes.
--
-- DATABASE IMPACT
--   patients               + blood_group_disputed_at (client writes ignored,
--                            like blood_group, 20261230200000)
--   patient_blood_groups   + voided_at, voided_by_id, voided_by_name,
--                            void_reason
--   patient_blood_group_changes  new; read with the chart, written only by
--                            change_patient_blood_group
--   patient_confirmed_group      excludes voided groupings
--   record_blood_group     sets the group only when there is none
--   change_patient_blood_group   new definer function; anon revoked
--   data                   none; groups already on record stand

-- ---------------------------------------------------------------------------
-- 1. Columns
-- ---------------------------------------------------------------------------
alter table public.patients
  add column if not exists blood_group_disputed_at timestamptz;

alter table public.patient_blood_groups
  add column if not exists voided_at timestamptz,
  add column if not exists voided_by_id uuid references public.profiles(id),
  add column if not exists voided_by_name text,
  add column if not exists void_reason text;

alter table public.patient_blood_groups
  drop constraint if exists patient_blood_groups_void_reason_check;
alter table public.patient_blood_groups
  add constraint patient_blood_groups_void_reason_check
  check (voided_at is null or length(trim(coalesce(void_reason, ''))) > 0);

-- ---------------------------------------------------------------------------
-- 2. The changes
-- ---------------------------------------------------------------------------
create table if not exists public.patient_blood_group_changes (
  id                     uuid primary key default gen_random_uuid(),
  patient_id             uuid not null references public.patients(id),
  from_group             text,
  to_group               text,
  reason                 text not null check (length(trim(reason)) > 0),
  voided_determinations  integer not null default 0,
  changed_by_id          uuid references public.profiles(id),
  changed_by_name        text not null,
  changed_at             timestamptz not null default now()
);

create index if not exists patient_blood_group_changes_patient_idx
  on public.patient_blood_group_changes (patient_id, changed_at desc);
create index if not exists patient_blood_group_changes_changed_by_idx
  on public.patient_blood_group_changes (changed_by_id);
create index if not exists patient_blood_groups_voided_by_idx
  on public.patient_blood_groups (voided_by_id);

alter table public.patient_blood_group_changes enable row level security;

drop policy if exists patient_blood_group_changes_select on public.patient_blood_group_changes;
create policy patient_blood_group_changes_select on public.patient_blood_group_changes
  for select to authenticated
  using ((select public.has_permission('view_patient_chart'))
         or (select public.has_permission('access_blood_bank')));

revoke all on public.patient_blood_group_changes from anon;
grant select on public.patient_blood_group_changes to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Two agreeing samples, voided ones left out
-- ---------------------------------------------------------------------------
-- Runs as its reader, like every view (01_schema_invariants).
create or replace view public.patient_confirmed_group
  with (security_invoker = true) as
  select patient_id,
         min(abo) as abo,
         min(rh) as rh,
         count(*) as determinations,
         bool_or(antibody_screen_positive) as antibody_screen_positive,
         max(determined_at) as confirmed_at
    from public.patient_blood_groups
   where voided_at is null
   group by patient_id
  having count(*) >= 2 and count(distinct abo) = 1 and count(distinct rh) = 1;

-- ---------------------------------------------------------------------------
-- 4. The group's spelling: "A+", "O-", "AB+"
-- ---------------------------------------------------------------------------
create or replace function public.blood_group_label(p_abo text, p_rh text)
returns text language sql immutable set search_path = public as $$
  select upper(p_abo) || case p_rh when 'positive' then '+' else '-' end
$$;

-- ---------------------------------------------------------------------------
-- 5. A client writes neither the group nor its dispute
-- ---------------------------------------------------------------------------
create or replace function public.patients_blood_group_guard()
returns trigger language plpgsql set search_path = public as $$
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.blood_group := null;
    new.blood_group_disputed_at := null;
  else
    new.blood_group := old.blood_group;
    new.blood_group_disputed_at := old.blood_group_disputed_at;
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. Recording a grouping
-- ---------------------------------------------------------------------------
create or replace function public.record_blood_group(
  p_patient_id               uuid,
  p_abo                      text,
  p_rh                       text,
  p_specimen_id              text,
  p_antibody_screen_positive boolean default false,
  p_antibody_specificity     text default null,
  p_notes                    text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_specimen text := nullif(trim(coalesce(p_specimen_id, '')), '');
  v_name     text;
  v_id       uuid;
  v_group    text := public.blood_group_label(p_abo, p_rh);
  v_current  text;
  v_prior    public.patient_blood_groups;
  v_mismatch boolean;
  v_against  text;
begin
  if not (public.has_permission('enter_lab_results')
          or public.has_permission('manage_blood_bank')) then
    raise exception 'You do not have permission to record a blood group.'
      using errcode = '42501';
  end if;
  if v_specimen is null then
    raise exception 'Name the specimen this group came from.' using errcode = '22023';
  end if;
  select blood_group into v_current from public.patients where id = p_patient_id for update;
  if not found then
    raise exception 'Patient % was not found.', p_patient_id using errcode = 'P0002';
  end if;
  if exists (
    select 1 from public.patient_blood_groups
     where patient_id = p_patient_id
       and lower(trim(specimen_id)) = lower(v_specimen)
  ) then
    raise exception
      'Specimen % has already been grouped. The second sample must be an independent draw.',
      v_specimen using errcode = '23505';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  insert into public.patient_blood_groups
    (patient_id, abo, rh, antibody_screen_positive, antibody_specificity,
     specimen_id, determined_by, determined_by_id, notes)
  values
    (p_patient_id, p_abo, p_rh, coalesce(p_antibody_screen_positive, false),
     p_antibody_specificity, v_specimen, coalesce(v_name, 'Laboratory'),
     auth.uid(), nullif(trim(coalesce(p_notes, '')), ''))
  returning id into v_id;

  -- A disagreement means one of these samples is not this patient's: with
  -- an earlier grouping still standing, or with the group on the record.
  select * into v_prior
    from public.patient_blood_groups
   where patient_id = p_patient_id
     and id <> v_id
     and voided_at is null
     and (abo <> p_abo or rh <> p_rh)
   limit 1;
  -- Kept before anything else: PERFORM resets FOUND.
  v_mismatch := found;
  if v_mismatch then
    v_against := format('an earlier specimen grouped %s',
                        public.blood_group_label(v_prior.abo, v_prior.rh));
  elsif v_current is not null and v_current <> v_group then
    v_mismatch := true;
    v_against := format('the group on record is %s', v_current);
  end if;

  if v_mismatch then
    perform public.notify_users(
      p_recipients    => public.users_with_permission('manage_blood_bank'),
      p_category      => 'lab_result',
      p_severity      => 'critical',
      p_title         => 'Blood group mismatch',
      p_body          => format(
        'Specimen %s grouped %s but %s. Regroup before issuing anything '
        'group-specific, then change the group on record with a reason.',
        v_specimen, v_group, v_against),
      p_dedupe_suffix => v_id::text,
      p_patient_id    => p_patient_id,
      p_source_table  => 'patient_blood_groups',
      p_source_id     => v_id
    );
  end if;

  -- The group on record is set once, by the first grouping that nothing
  -- contradicts. After that a grouping confirms it or disputes it; only
  -- change_patient_blood_group changes it.
  if v_current is null then
    if not v_mismatch then
      update public.patients
         set blood_group = v_group, blood_group_disputed_at = null
       where id = p_patient_id;
    end if;
  elsif v_mismatch then
    update public.patients
       set blood_group_disputed_at = coalesce(blood_group_disputed_at, now())
     where id = p_patient_id;
  end if;

  return v_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Changing it, with a reason
-- ---------------------------------------------------------------------------
create or replace function public.change_patient_blood_group(
  p_patient_id uuid,
  p_group      text,
  p_reason     text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_reason   text := nullif(trim(coalesce(p_reason, '')), '');
  v_group    text := nullif(upper(trim(coalesce(p_group, ''))), '');
  v_abo      text;
  v_rh       text;
  v_current  text;
  v_disputed timestamptz;
  v_name     text;
  v_voided   integer := 0;
  v_id       uuid;
begin
  if not (public.has_permission('enter_lab_results')
          or public.has_permission('manage_blood_bank')) then
    raise exception 'You do not have permission to change a blood group.'
      using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'Say why the blood group is being changed.' using errcode = '22023';
  end if;
  select blood_group, blood_group_disputed_at into v_current, v_disputed
    from public.patients where id = p_patient_id for update;
  if not found then
    raise exception 'Patient % was not found.', p_patient_id using errcode = 'P0002';
  end if;

  if v_group is not null then
    if v_group !~ '^(A|B|AB|O)[+-]$' then
      raise exception 'A blood group is A, B, AB or O, then + or -.' using errcode = '22023';
    end if;
    v_abo := lower(rtrim(v_group, '+-'));
    v_rh  := case right(v_group, 1) when '+' then 'positive' else 'negative' end;
    -- Backed by a specimen: the new group is one the laboratory found.
    if not exists (
      select 1 from public.patient_blood_groups
       where patient_id = p_patient_id and voided_at is null
         and abo = v_abo and rh = v_rh
    ) then
      raise exception 'No grouping on record found %. Group a sample first.', v_group
        using errcode = '22023';
    end if;
  end if;

  if v_group is not distinct from v_current and v_disputed is null then
    raise exception 'The blood group on record is already %.', coalesce(v_current, 'empty')
      using errcode = '22023';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  -- The groupings this overrules are not this patient's, for the same reason.
  if v_group is not null then
    update public.patient_blood_groups
       set voided_at = now(), voided_by_id = auth.uid(),
           voided_by_name = coalesce(v_name, 'Unknown'), void_reason = v_reason
     where patient_id = p_patient_id and voided_at is null
       and (abo <> v_abo or rh <> v_rh);
    get diagnostics v_voided = row_count;
  end if;

  update public.patients
     set blood_group = v_group, blood_group_disputed_at = null
   where id = p_patient_id;

  insert into public.patient_blood_group_changes
    (patient_id, from_group, to_group, reason, voided_determinations,
     changed_by_id, changed_by_name)
  values
    (p_patient_id, v_current, v_group, v_reason, v_voided,
     auth.uid(), coalesce(v_name, 'Unknown'))
  returning id into v_id;

  return v_id;
end;
$$;

revoke all on function public.change_patient_blood_group(uuid, text, text) from public, anon;
grant execute on function public.change_patient_blood_group(uuid, text, text) to authenticated;
revoke all on function public.record_blood_group(uuid, text, text, text, boolean, text, text) from public, anon;
grant execute on function public.record_blood_group(uuid, text, text, text, boolean, text, text) to authenticated;
