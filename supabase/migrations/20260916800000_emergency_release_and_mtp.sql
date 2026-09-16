-- Migration: 20260916800000_emergency_release_and_mtp.sql
-- Description: Emergency release and the massive transfusion protocol
-- (docs/blood-bank-design.md phase 5).
--
-- Everything built so far refuses. That is right for a crossmatched issue and
-- wrong for a haemorrhage: a patient bleeding out cannot wait 45 minutes for
-- a crossmatch, and uncrossmatched O negative is correct practice, not a
-- workaround. So this path always succeeds while stock exists. It records who
-- authorised it and why, tells the blood bank loudly, and raises the
-- crossmatch to be done behind the patient rather than in front of them.
--
--   - blood_units.released_uncrossmatched marks a bag that went out without
--     one, so it is visible everywhere afterwards rather than looking like
--     any other issue.
--   - emergency_release takes what is universal for the component, soonest
--     use-by first. Red cells are O negative; where those are gone it will
--     take O positive, but only for someone who cannot be sensitised by it -
--     never for a woman of childbearing potential, whatever the hurry. That
--     is the one door this migration does not open.
--   - It asks for no crossmatch and no confirmed group. It still refuses an
--     expired or unscreened unit: those are not speed trade-offs, they are
--     just unsafe.
--   - A retrospective crossmatch is raised as a laboratory action on the
--     patient's plan, so the work appears in the lab portal's worklist like
--     any other order instead of living in someone's memory.
--   - activate_mtp releases a pack in the configured ratio, defaulting to
--     1:1:1. blood_mtp_ratios is master data: a facility that packs
--     differently edits the table, not this function.

-- ---------------------------------------------------------------------------
-- 1. A bag that went out uncrossmatched says so
-- ---------------------------------------------------------------------------
alter table public.blood_units
  add column if not exists released_uncrossmatched boolean not null default false;

comment on column public.blood_units.released_uncrossmatched is
  'Issued without a crossmatch under emergency_release. The retrospective crossmatch is still owed.';

-- ---------------------------------------------------------------------------
-- 2. What a pack is
-- ---------------------------------------------------------------------------
create table if not exists public.blood_mtp_ratios (
  component      text primary key,
  units_per_pack int  not null,
  sort_order     int  not null default 0,
  constraint blood_mtp_ratios_component_check
    check (component in ('prbc', 'wholeBlood', 'ffp', 'platelets', 'cryoprecipitate')),
  constraint blood_mtp_ratios_units_check check (units_per_pack > 0)
);

comment on table public.blood_mtp_ratios is
  'How many units of each component make one MTP pack. Seeded 1:1:1; a facility that packs differently edits this.';

insert into public.blood_mtp_ratios (component, units_per_pack, sort_order) values
  ('prbc', 4, 1), ('ffp', 4, 2), ('platelets', 4, 3)
on conflict (component) do nothing;

alter table public.blood_mtp_ratios enable row level security;

drop policy if exists blood_mtp_ratios_select on public.blood_mtp_ratios;
create policy blood_mtp_ratios_select on public.blood_mtp_ratios
  for select using (public.is_active_user());

drop policy if exists blood_mtp_ratios_write on public.blood_mtp_ratios;
create policy blood_mtp_ratios_write on public.blood_mtp_ratios for all
  using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

-- ---------------------------------------------------------------------------
-- 3. Emergency release
-- ---------------------------------------------------------------------------

-- Which units may go out uncrossmatched for this patient and component, in
-- the order they should be reached for. Red cells prefer O negative; O
-- positive is a fallback that is simply absent for anyone it could sensitise.
create or replace function public.emergency_candidates(
  p_component  text,
  p_patient_id uuid
)
returns setof public.blood_units
language sql
stable
security definer
set search_path = public
as $$
  select u.*
    from public.blood_units u
   where u.status = 'available'
     and public.blood_unit_use_by(u.component, u.expires_at, u.thawed_at) > now()
     and public.blood_screening_complete(u.screening)
     and u.component = p_component
     and (
       case
         when p_component in ('prbc', 'wholeBlood') then
           u.abo = 'o' and (
             u.rh = 'negative'
             or not public.patient_childbearing_potential(p_patient_id)
           )
         when p_component in ('ffp', 'cryoprecipitate') then u.abo = 'ab'
         -- Platelets have no universal group, so there is nothing to release
         -- blind; they wait for a group.
         else false
       end
     )
   -- O negative first, then soonest to expire: spend the bag that would be
   -- wasted before the one that would not.
   order by (u.rh = 'negative') desc,
            public.blood_unit_use_by(u.component, u.expires_at, u.thawed_at)
$$;

comment on function public.emergency_candidates(text, uuid) is
  'Units that may go out uncrossmatched for this patient, best first. Empty for platelets, and for RhD positive to anyone who could be sensitised.';

create or replace function public.emergency_release(
  p_patient_id    uuid,
  p_component     text,
  p_count         int,
  p_reason        text,
  p_authoriser_id uuid default null
)
returns setof uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_reason  text := nullif(trim(coalesce(p_reason, '')), '');
  v_unit    public.blood_units;
  v_taken   int := 0;
  v_ids     uuid[] := '{}';
  v_plan    uuid;
begin
  if not public.has_permission('issue_blood') then
    raise exception 'You do not have permission to issue blood.' using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'Say why blood is being released uncrossmatched.' using errcode = '22023';
  end if;
  if coalesce(p_count, 0) < 1 then
    raise exception 'Say how many units are needed.' using errcode = '22023';
  end if;
  if not exists (select 1 from public.patients where id = p_patient_id) then
    raise exception 'Patient % was not found.', p_patient_id using errcode = 'P0002';
  end if;

  for v_unit in
    select * from public.emergency_candidates(p_component, p_patient_id)
     limit p_count
     for update
  loop
    perform public.record_blood_unit_event(
      v_unit, 'issued', 'Emergency release: ' || v_reason, p_patient_id,
      jsonb_build_object('authoriserId', p_authoriser_id, 'uncrossmatched', true));
    update public.blood_units
       set status = 'issued',
           reserved_for_patient_id = p_patient_id,
           issued_at = now(),
           released_uncrossmatched = true,
           updated_at = now()
     where id = v_unit.id;
    v_ids := v_ids || v_unit.id;
    v_taken := v_taken + 1;
  end loop;

  -- Nothing is raised when stock runs short: some blood now beats none while
  -- the argument is had. The caller is told how many came, and the blood bank
  -- is told either way.
  if v_taken > 0 then
    -- The crossmatch still has to happen; it happens behind the patient.
    select id into v_plan
      from public.plans
     where patient_id = p_patient_id and status = 'active'
     order by created_at desc
     limit 1;

    if v_plan is not null then
      -- actions has no requested_by: 20260904's rework left only
      -- requested_by_id, which defaults to the acting user.
      insert into public.actions
        (patient_id, encounter_id, plan_id,
         priority, status, category, title, description, details)
      select p_patient_id, pl.encounter_id, pl.id,
             'stat', 'requested', 'laboratory',
             'Retrospective crossmatch',
             format('%s unit(s) of %s released uncrossmatched: %s',
                    v_taken, p_component, v_reason),
             jsonb_build_object(
               'tests', jsonb_build_array('Crossmatch', 'Group and screen'),
               'bloodUnitIds', to_jsonb(v_ids),
               'emergencyRelease', true)
        from public.plans pl where pl.id = v_plan;
    end if;
  end if;

  perform public.notify_users(
    p_recipients    => public.users_with_permission('manage_blood_bank'),
    p_category      => 'blood_emergency',
    p_severity      => 'critical',
    p_title         => case when v_taken > 0
                            then 'Uncrossmatched blood released'
                            else 'Emergency release found no stock' end,
    p_body          => case when v_taken > 0
                            then format('%s of %s requested unit(s) of %s went out uncrossmatched: %s. Crossmatch retrospectively.',
                                        v_taken, p_count, p_component, v_reason)
                            else format('No universal %s was available: %s.', p_component, v_reason) end,
    p_dedupe_suffix => gen_random_uuid()::text,
    p_patient_id    => p_patient_id,
    p_action_route  => '/blood-bank'
  );

  return query select unnest(v_ids);
end;
$$;

comment on function public.emergency_release(uuid, text, int, text, uuid) is
  'Issues universal units uncrossmatched. Never blocks: returns what it could find, and tells the blood bank either way.';

-- ---------------------------------------------------------------------------
-- 4. Massive transfusion
-- ---------------------------------------------------------------------------
create table if not exists public.blood_mtp_activations (
  id           uuid primary key default gen_random_uuid(),
  patient_id   uuid not null references public.patients (id),
  activated_by text not null,
  activated_by_id uuid,
  activated_at timestamptz not null default now(),
  reason       text not null,
  pack_number  int  not null default 1,
  deactivated_at timestamptz
);

create index if not exists blood_mtp_activations_patient_idx
  on public.blood_mtp_activations (patient_id, activated_at desc);

comment on table public.blood_mtp_activations is
  'Each MTP pack released for a patient. pack_number counts up within one activation run.';

alter table public.blood_mtp_activations enable row level security;

drop policy if exists blood_mtp_activations_select on public.blood_mtp_activations;
create policy blood_mtp_activations_select on public.blood_mtp_activations
  for select using (public.is_active_user());

-- Releases one pack in the configured ratio. Each component goes out under
-- emergency_release, so a pack is short exactly where the fridge is short and
-- the blood bank hears about each gap.
create or replace function public.activate_mtp(
  p_patient_id uuid,
  p_reason     text
)
returns table (component text, units_released int, units_wanted int)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
  v_name   text;
  v_pack   int;
  v_ratio  record;
  v_got    int;
begin
  if not public.has_permission('issue_blood') then
    raise exception 'You do not have permission to issue blood.' using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'Say why the protocol is being activated.' using errcode = '22023';
  end if;

  select coalesce(max(pack_number), 0) + 1 into v_pack
    from public.blood_mtp_activations
   where patient_id = p_patient_id
     and activated_at > now() - interval '24 hours';

  select name into v_name from public.profiles where id = auth.uid();
  insert into public.blood_mtp_activations
    (patient_id, activated_by, activated_by_id, reason, pack_number)
  values (p_patient_id, coalesce(v_name, 'Blood bank'), auth.uid(), v_reason, v_pack);

  for v_ratio in
    select * from public.blood_mtp_ratios order by sort_order, component
  loop
    select count(*) into v_got from public.emergency_release(
      p_patient_id, v_ratio.component, v_ratio.units_per_pack,
      format('MTP pack %s: %s', v_pack, v_reason));
    component      := v_ratio.component;
    units_released := v_got;
    units_wanted   := v_ratio.units_per_pack;
    return next;
  end loop;
end;
$$;

comment on function public.activate_mtp(uuid, text) is
  'Releases one MTP pack in the configured ratio. Reports what each component actually yielded.';

-- What has actually gone in, so the running ratio is visible rather than
-- remembered. Counts transfused units, not released ones: a pack that is
-- still in the cooler has not resuscitated anybody.
create or replace view public.blood_mtp_progress
with (security_invoker = true) as
  select u.reserved_for_patient_id as patient_id,
         u.component,
         count(*) filter (where u.status = 'transfused') as transfused,
         count(*) filter (where u.status = 'issued')     as issued,
         count(*) filter (where u.released_uncrossmatched
                            and u.status in ('issued', 'transfused')) as uncrossmatched
    from public.blood_units u
   where u.reserved_for_patient_id is not null
   group by u.reserved_for_patient_id, u.component;

comment on view public.blood_mtp_progress is
  'Units given and out, per patient and component: the running ratio of a massive transfusion.';
