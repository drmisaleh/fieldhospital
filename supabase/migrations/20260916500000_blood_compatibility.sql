-- Migration: 20260916500000_blood_compatibility.sql
-- Description: Typed ABO/RhD, the compatibility matrix, and the two-sample
-- rule (docs/blood-bank-design.md phase 2). Compatibility becomes decidable.
--
-- patients.blood_group is free text (20260822193100:44): 'A+', 'A pos' and
-- 'A POS' are three values to a comparison and one to a person, ABO and RhD
-- are not separated, and nothing records an antibody screen or how the group
-- was arrived at. Nothing can be decided from it, so nothing was.
--
--   - patient_blood_groups: one row per determination, each naming the
--     specimen it came from. Never updated: a regroup is a new row, because
--     the history is the evidence.
--   - patient_confirmed_group: the two-sample rule. A patient's ABO is
--     confirmed only by two results that agree, from two independently drawn
--     specimens. This is the control that catches a mislabelled tube, which
--     is the commonest route to a fatal wrong-unit transfusion - the check at
--     the bedside is the last barrier, not the first.
--   - blood_compatibility: ABO by component, as seeded data rather than code.
--     Red cells and plasma run in opposite directions and that is the rule a
--     tired technician inverts at 03:00, so it is stated once, as rows, and
--     check_blood_compatibility reads it.
--   - RhD is decided in the function rather than held in the matrix, which
--     departs from the design's §3.3 sketch: the rule turns on whether the
--     recipient could become pregnant, and that is a property of the patient,
--     not an axis of a component/group table. Folding it in would have meant
--     320 rows that still could not answer the question.
--
-- record_blood_group refuses a second determination from a specimen already
-- used, and raises a critical alert when a new result disagrees with what is
-- on file - two disagreeing samples mean one of them is the wrong patient.

-- ---------------------------------------------------------------------------
-- 1. patient_blood_groups
-- ---------------------------------------------------------------------------
create table if not exists public.patient_blood_groups (
  id                       uuid primary key default gen_random_uuid(),
  patient_id               uuid not null references public.patients (id),
  abo                      text not null,
  rh                       text not null,
  antibody_screen_positive boolean not null default false,
  antibody_specificity     text,
  -- The tube this came from. Two determinations from one specimen are one
  -- determination: the point of the rule is a second draw.
  specimen_id              text not null,
  determined_at            timestamptz not null default now(),
  determined_by            text not null,
  determined_by_id         uuid,
  notes                    text,
  created_at               timestamptz not null default now(),
  constraint patient_blood_groups_abo_check check (abo in ('o', 'a', 'b', 'ab')),
  constraint patient_blood_groups_rh_check check (rh in ('positive', 'negative')),
  constraint patient_blood_groups_specimen_check
    check (length(trim(specimen_id)) > 0),
  constraint patient_blood_groups_specificity_check
    check (not antibody_screen_positive or antibody_specificity is not null)
);

create unique index if not exists patient_blood_groups_specimen_uidx
  on public.patient_blood_groups (patient_id, lower(trim(specimen_id)));
create index if not exists patient_blood_groups_patient_idx
  on public.patient_blood_groups (patient_id, determined_at desc);

comment on table public.patient_blood_groups is
  'One ABO/RhD determination, naming the specimen it came from. Never updated: a regroup is a new row.';

-- ---------------------------------------------------------------------------
-- 2. The two-sample rule
-- ---------------------------------------------------------------------------
create or replace view public.patient_confirmed_group
with (security_invoker = true) as
  select patient_id,
         min(abo)                        as abo,
         min(rh)                         as rh,
         count(*)                        as determinations,
         bool_or(antibody_screen_positive) as antibody_screen_positive,
         max(determined_at)              as confirmed_at
    from public.patient_blood_groups
   group by patient_id
  having count(*) >= 2
     -- Every determination agrees. One dissenting result and the patient has
     -- no confirmed group at all, which is the safe answer.
     and count(distinct abo) = 1
     and count(distinct rh) = 1;

comment on view public.patient_confirmed_group is
  'A patient whose ABO/RhD is confirmed: two or more agreeing determinations from separate specimens.';

-- ---------------------------------------------------------------------------
-- 3. The compatibility matrix, as data
-- ---------------------------------------------------------------------------
create table if not exists public.blood_compatibility (
  component         text not null,
  recipient_abo     text not null,
  donor_abo         text not null,
  allowed           boolean not null,
  requires_override boolean not null default false,
  note              text,
  primary key (component, recipient_abo, donor_abo),
  constraint blood_compatibility_component_check
    check (component in ('prbc', 'wholeBlood', 'ffp', 'platelets', 'cryoprecipitate')),
  constraint blood_compatibility_recipient_check
    check (recipient_abo in ('o', 'a', 'b', 'ab')),
  constraint blood_compatibility_donor_check
    check (donor_abo in ('o', 'a', 'b', 'ab'))
);

comment on table public.blood_compatibility is
  'ABO compatibility by component. Red cells and plasma run in opposite directions; this states it once.';

-- Red cells: the donor's cells must carry no antigen the recipient has an
-- antibody to. O gives to all, AB receives from all.
insert into public.blood_compatibility (component, recipient_abo, donor_abo, allowed)
select c.component, r.abo, d.abo,
       case r.abo
         when 'o'  then d.abo = 'o'
         when 'a'  then d.abo in ('a', 'o')
         when 'b'  then d.abo in ('b', 'o')
         when 'ab' then true
       end
  from (values ('prbc'), ('wholeBlood')) as c(component)
 cross join (values ('o'), ('a'), ('b'), ('ab')) as r(abo)
 cross join (values ('o'), ('a'), ('b'), ('ab')) as d(abo)
on conflict (component, recipient_abo, donor_abo) do update
  set allowed = excluded.allowed;

-- Plasma and cryoprecipitate: the inverse. The plasma carries the antibodies,
-- so AB gives to all and O receives from all.
insert into public.blood_compatibility (component, recipient_abo, donor_abo, allowed)
select c.component, r.abo, d.abo,
       case r.abo
         when 'o'  then true
         when 'a'  then d.abo in ('a', 'ab')
         when 'b'  then d.abo in ('b', 'ab')
         when 'ab' then d.abo = 'ab'
       end
  from (values ('ffp'), ('cryoprecipitate')) as c(component)
 cross join (values ('o'), ('a'), ('b'), ('ab')) as r(abo)
 cross join (values ('o'), ('a'), ('b'), ('ab')) as d(abo)
on conflict (component, recipient_abo, donor_abo) do update
  set allowed = excluded.allowed;

-- Platelets: ABO-identical is preferred but any group may be given, because
-- the red cell content is small and a platelet count that is falling will not
-- wait. Non-identical is allowed with a recorded reason.
insert into public.blood_compatibility
  (component, recipient_abo, donor_abo, allowed, requires_override, note)
select 'platelets', r.abo, d.abo, true, r.abo <> d.abo,
       case when r.abo <> d.abo
            then 'Not ABO-identical; record the reason.' end
  from (values ('o'), ('a'), ('b'), ('ab')) as r(abo)
 cross join (values ('o'), ('a'), ('b'), ('ab')) as d(abo)
on conflict (component, recipient_abo, donor_abo) do update
  set allowed           = excluded.allowed,
      requires_override = excluded.requires_override,
      note              = excluded.note;

alter table public.blood_compatibility enable row level security;

drop policy if exists blood_compatibility_select on public.blood_compatibility;
create policy blood_compatibility_select on public.blood_compatibility
  for select using (public.is_active_user());

drop policy if exists blood_compatibility_write on public.blood_compatibility;
create policy blood_compatibility_write on public.blood_compatibility for all
  using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

alter table public.patient_blood_groups enable row level security;

drop policy if exists patient_blood_groups_select on public.patient_blood_groups;
create policy patient_blood_groups_select on public.patient_blood_groups
  for select using (public.is_active_user());

-- ---------------------------------------------------------------------------
-- 4. Could this recipient become pregnant?
-- ---------------------------------------------------------------------------
-- An RhD-negative unit is not merely preferable for such a patient: an RhD
-- sensitisation now is haemolytic disease in a future newborn, which is why
-- the answer below is a refusal and not a warning. 50 is the upper bound the
-- blood bank works to; a facility that wants another number changes it here.
create or replace function public.patient_childbearing_potential(p_patient_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select p.gender = 'female'
       and p.date_of_birth > (current_date - interval '50 years')
      from public.patients p
     where p.id = p_patient_id
  ), false);
$$;

comment on function public.patient_childbearing_potential(uuid) is
  'True for a female patient under 50: an RhD-positive cellular unit is refused outright, not warned about.';

-- ---------------------------------------------------------------------------
-- 5. The decision
-- ---------------------------------------------------------------------------
create or replace function public.check_blood_compatibility(
  p_component              text,
  p_recipient_abo          text,
  p_recipient_rh           text,
  p_donor_abo              text,
  p_donor_rh               text,
  p_recipient_childbearing boolean default false
)
returns table (allowed boolean, requires_override boolean, reason text)
language plpgsql
stable
set search_path = public
as $$
declare
  v_row       public.blood_compatibility;
  v_cellular  boolean := p_component in ('prbc', 'wholeBlood', 'platelets');
begin
  select * into v_row
    from public.blood_compatibility
   where component = p_component
     and recipient_abo = p_recipient_abo
     and donor_abo = p_donor_abo;

  if not found then
    return query select false, false,
      format('No compatibility rule for %s %s to %s.',
             p_component, p_donor_abo, p_recipient_abo);
    return;
  end if;

  if not v_row.allowed then
    return query select false, false,
      format('ABO incompatible: %s %s cannot be given to %s.',
             upper(p_donor_abo), p_component, upper(p_recipient_abo));
    return;
  end if;

  -- Plasma carries no red cells, so RhD does not constrain it.
  if v_cellular and p_recipient_rh = 'negative' and p_donor_rh = 'positive' then
    if p_recipient_childbearing then
      return query select false, false,
        'RhD positive cannot be given to an RhD negative patient of childbearing potential.';
      return;
    end if;
    return query select true, true,
      'RhD positive to an RhD negative patient: record the reason.';
    return;
  end if;

  return query select true, v_row.requires_override, v_row.note;
end;
$$;

comment on function public.check_blood_compatibility(text, text, text, text, text, boolean) is
  'Whether a donor unit may be given to a recipient: ABO from the matrix, RhD by rule.';

-- ---------------------------------------------------------------------------
-- 6. Recording a determination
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
  v_prior    public.patient_blood_groups;
begin
  if not (public.has_permission('enter_lab_results')
          or public.has_permission('manage_blood_bank')) then
    raise exception 'You do not have permission to record a blood group.'
      using errcode = '42501';
  end if;
  if v_specimen is null then
    raise exception 'Name the specimen this group came from.' using errcode = '22023';
  end if;
  if not exists (select 1 from public.patients where id = p_patient_id) then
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

  -- A disagreement means one of these samples is not this patient's. Say so
  -- loudly: until it is resolved the patient has no confirmed group, so
  -- nothing group-specific can be issued.
  select * into v_prior
    from public.patient_blood_groups
   where patient_id = p_patient_id
     and id <> v_id
     and (abo <> p_abo or rh <> p_rh)
   limit 1;

  if found then
    perform public.notify_users(
      p_recipients    => public.users_with_permission('manage_blood_bank'),
      p_category      => 'lab_result',
      p_severity      => 'critical',
      p_title         => 'Blood group mismatch',
      p_body          => format(
        'Specimen %s grouped %s %s but an earlier specimen grouped %s %s. '
        'Regroup before issuing anything group-specific.',
        v_specimen, upper(p_abo), p_rh, upper(v_prior.abo), v_prior.rh),
      p_dedupe_suffix => v_id::text,
      p_patient_id    => p_patient_id,
      p_source_table  => 'patient_blood_groups',
      p_source_id     => v_id
    );
  end if;

  return v_id;
end;
$$;
