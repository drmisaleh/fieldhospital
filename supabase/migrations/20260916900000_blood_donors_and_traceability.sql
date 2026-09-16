-- Migration: 20260916900000_blood_donors_and_traceability.sql
-- Description: Donors, the walking panel, lookback, reaction quarantine and
-- wastage (docs/blood-bank-design.md phase 6).
--
-- Fresh whole blood from a pre-screened on-call panel is the real supply in
-- most deployments, so the panel is modelled rather than assumed away. And
-- because every unit now has an identity and an append-only ledger, four
-- questions that were unanswerable become single queries: who received blood
-- from a donor who later tested positive, where did the unit that caused this
-- reaction come from, what is being thrown away and why, and what became of
-- every unit we ever received.
--
--   - blood_donors is personal data. It is readable only with
--     manage_blood_bank, not by every signed-in user the way stock is, and
--     nothing joins a donor into anything a clinician sees at the bedside.
--   - A donation is the collection event; a unit is what came out of it. One
--     donation can yield red cells, plasma and platelets, and a lookback has
--     to reach all three, so the link is unit -> donation -> donor.
--   - Eligibility is derived, never stored: 90 days since the last donation
--     and not deferred. A stored flag goes stale the moment a clock ticks.
--   - A haemolytic or anaphylactic reaction quarantines every other unit from
--     the same donation, by trigger rather than by anyone remembering. The
--     other components of that donation are in the same fridge and the
--     investigation has not happened yet.
--   - Wastage is counted by reason and location, because that is the number
--     that changes ordering behaviour in a field hospital.

-- ---------------------------------------------------------------------------
-- 1. How long between donations
-- ---------------------------------------------------------------------------
create or replace function public.blood_donation_interval()
returns interval language sql immutable as $$ select interval '90 days' $$;

comment on function public.blood_donation_interval() is
  'Minimum gap between whole blood donations. 90 days; a facility with another policy edits this.';

-- ---------------------------------------------------------------------------
-- 2. The panel
-- ---------------------------------------------------------------------------
create table if not exists public.blood_donors (
  id               uuid primary key default gen_random_uuid(),
  name             text not null,
  abo              text not null,
  rh               text not null,
  contact          text,
  -- A deferral with no date is permanent; with one, it lapses on its own.
  is_deferred      boolean not null default false,
  deferral_reason  text,
  deferred_until   timestamptz,
  notes            text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  constraint blood_donors_name_check check (length(trim(name)) > 0),
  constraint blood_donors_abo_check check (abo in ('o', 'a', 'b', 'ab')),
  constraint blood_donors_rh_check check (rh in ('positive', 'negative')),
  constraint blood_donors_deferral_check
    check (not is_deferred or nullif(trim(coalesce(deferral_reason, '')), '') is not null)
);

create index if not exists blood_donors_group_idx on public.blood_donors (abo, rh);

comment on table public.blood_donors is
  'The walking donor panel. Personal data: readable only with manage_blood_bank.';

create table if not exists public.blood_donations (
  id           uuid primary key default gen_random_uuid(),
  donor_id     uuid not null references public.blood_donors (id),
  collected_at timestamptz not null default now(),
  collected_by text,
  collected_by_id uuid,
  volume_ml    numeric,
  notes        text,
  created_at   timestamptz not null default now(),
  constraint blood_donations_volume_check check (volume_ml is null or volume_ml > 0)
);

create index if not exists blood_donations_donor_idx
  on public.blood_donations (donor_id, collected_at desc);

comment on table public.blood_donations is
  'One collection from one donor. A donation can yield several units; lookback goes unit -> donation -> donor.';

-- The unit's donation. blood_units.donor_id from phase 1 stays for a unit
-- booked in against a donor with no collection record of its own.
alter table public.blood_units
  add column if not exists donation_id uuid references public.blood_donations (id);

create index if not exists blood_units_donation_idx
  on public.blood_units (donation_id) where donation_id is not null;

-- Personal data, and only the blood bank's.
alter table public.blood_donors enable row level security;
alter table public.blood_donations enable row level security;

drop policy if exists blood_donors_select on public.blood_donors;
create policy blood_donors_select on public.blood_donors
  for select using (public.has_permission('manage_blood_bank'));

drop policy if exists blood_donors_write on public.blood_donors;
create policy blood_donors_write on public.blood_donors for all
  using (public.has_permission('manage_blood_bank'))
  with check (public.has_permission('manage_blood_bank'));

drop policy if exists blood_donations_select on public.blood_donations;
create policy blood_donations_select on public.blood_donations
  for select using (public.has_permission('manage_blood_bank'));

drop policy if exists blood_donations_write on public.blood_donations;
create policy blood_donations_write on public.blood_donations for all
  using (public.has_permission('manage_blood_bank'))
  with check (public.has_permission('manage_blood_bank'));

-- ---------------------------------------------------------------------------
-- 3. Who can be called in
-- ---------------------------------------------------------------------------
-- Derived, never stored: a flag saying "eligible" is wrong the moment a clock
-- ticks past it.
create or replace view public.blood_donor_eligibility
with (security_invoker = true) as
  select d.id            as donor_id,
         d.name,
         d.abo,
         d.rh,
         d.contact,
         d.is_deferred,
         d.deferral_reason,
         d.deferred_until,
         last.collected_at as last_donated_at,
         case
           when last.collected_at is null then null
           else last.collected_at + public.blood_donation_interval()
         end as next_eligible_at,
         (
           not (d.is_deferred
                and (d.deferred_until is null or d.deferred_until > now()))
           and (last.collected_at is null
                or last.collected_at + public.blood_donation_interval() <= now())
         ) as is_eligible
    from public.blood_donors d
    left join lateral (
      select max(collected_at) as collected_at
        from public.blood_donations x where x.donor_id = d.id
    ) last on true;

comment on view public.blood_donor_eligibility is
  'The panel with eligibility worked out: not deferred, and 90 days since their last donation.';

-- ---------------------------------------------------------------------------
-- 4. Lookback, both directions
-- ---------------------------------------------------------------------------

-- A donor later tests positive: everyone who received blood from them.
create or replace function public.blood_lookback_recipients(p_donor_id uuid)
returns table (
  patient_id      uuid,
  patient_name    text,
  donation_number text,
  component       text,
  donated_at      timestamptz,
  unit_status     text
)
language sql
stable
security definer
set search_path = public
as $$
  select u.reserved_for_patient_id,
         p.name,
         u.donation_number,
         u.component,
         coalesce(dn.collected_at, u.collected_at),
         u.status
    from public.blood_units u
    left join public.blood_donations dn on dn.id = u.donation_id
    left join public.patients p on p.id = u.reserved_for_patient_id
   where (dn.donor_id = p_donor_id or u.donor_id = p_donor_id)
     and u.status in ('issued', 'transfused')
   order by coalesce(dn.collected_at, u.collected_at) desc;
$$;

comment on function public.blood_lookback_recipients(uuid) is
  'Every patient who received blood from this donor. The query a positive donor result turns into.';

-- A recipient reacts: where that unit came from, and what else came with it.
create or replace function public.blood_unit_provenance(p_blood_unit_id uuid)
returns table (
  donation_number text,
  component       text,
  donor_id        uuid,
  donor_name      text,
  collected_at    timestamptz,
  sibling_number  text,
  sibling_component text,
  sibling_status  text
)
language sql
stable
security definer
set search_path = public
as $$
  select u.donation_number,
         u.component,
         d.id,
         d.name,
         coalesce(dn.collected_at, u.collected_at),
         sib.donation_number,
         sib.component,
         sib.status
    from public.blood_units u
    left join public.blood_donations dn on dn.id = u.donation_id
    left join public.blood_donors d on d.id = coalesce(dn.donor_id, u.donor_id)
    left join public.blood_units sib
           on sib.donation_id is not null
          and sib.donation_id = u.donation_id
          and sib.id <> u.id
   where u.id = p_blood_unit_id;
$$;

comment on function public.blood_unit_provenance(uuid) is
  'Where a unit came from and what else came out of the same donation. The query a reaction turns into.';

-- ---------------------------------------------------------------------------
-- 5. A serious reaction quarantines the rest of that donation
-- ---------------------------------------------------------------------------
-- Haemolytic and anaphylactic reactions put the donation itself in doubt, and
-- its other components are in the same fridge. A febrile or mild allergic
-- reaction does not: quarantining the stock every time someone spikes a
-- temperature would empty a field hospital's fridge for nothing.
create or replace function public.quarantine_donation_on_reaction()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_type     text := new.reaction ->> 'type';
  v_unit     public.blood_units;
  v_sibling  public.blood_units;
  v_count    int := 0;
begin
  if new.timepoint <> 'reaction' or new.blood_unit_id is null then
    return new;
  end if;
  if coalesce(v_type, '') not in ('haemolytic', 'anaphylaxis') then
    return new;
  end if;

  select * into v_unit from public.blood_units where id = new.blood_unit_id;
  if not found or v_unit.donation_id is null then
    return new;
  end if;

  for v_sibling in
    select * from public.blood_units
     where donation_id = v_unit.donation_id
       and id <> v_unit.id
       and status in ('quarantine', 'available', 'reserved', 'crossmatched', 'returned')
     for update
  loop
    insert into public.blood_unit_events
      (blood_unit_id, from_status, to_status, patient_id, performed_by, reason)
    values (v_sibling.id, v_sibling.status, 'quarantine', new.patient_id,
            'Reaction investigation',
            format('Sibling of %s, which caused a %s reaction',
                   v_unit.donation_number, v_type));
    update public.blood_units
       set status = 'quarantine', reserved_for_patient_id = null, updated_at = now()
     where id = v_sibling.id;
    v_count := v_count + 1;
  end loop;

  if v_count > 0 then
    perform public.notify_users(
      p_recipients    => public.users_with_permission('manage_blood_bank'),
      p_category      => 'blood_reaction',
      p_severity      => 'critical',
      p_title         => 'Donation quarantined after a reaction',
      p_body          => format(
        '%s unit(s) from the donation that produced %s are quarantined after a %s reaction.',
        v_count, v_unit.donation_number, v_type),
      p_dedupe_suffix => new.id::text,
      p_patient_id    => new.patient_id,
      p_action_route  => '/blood-bank'
    );
  end if;

  return new;
end;
$$;

drop trigger if exists transfusion_reaction_quarantines_donation
  on public.transfusion_observations;
create trigger transfusion_reaction_quarantines_donation
  after insert on public.transfusion_observations
  for each row execute function public.quarantine_donation_on_reaction();

-- ---------------------------------------------------------------------------
-- 6. What is being thrown away
-- ---------------------------------------------------------------------------
create or replace view public.blood_wastage
with (security_invoker = true) as
  select coalesce(discard_reason, 'unstated') as reason,
         component,
         location_code,
         count(*)                             as units,
         sum(volume_ml)                       as volume_ml,
         min(discarded_at)                    as first_discarded,
         max(discarded_at)                    as last_discarded
    from public.blood_units
   where status = 'discarded'
   group by coalesce(discard_reason, 'unstated'), component, location_code;

comment on view public.blood_wastage is
  'Units discarded by reason, component and location: the number that changes ordering behaviour.';

-- What became of everything ever received. The fate of a unit is a
-- regulatory question and nobody can answer it from paper.
create or replace view public.blood_unit_fate
with (security_invoker = true) as
  select component,
         count(*)                                          as received,
         count(*) filter (where status = 'transfused')      as transfused,
         count(*) filter (where status = 'discarded')       as discarded,
         count(*) filter (where status in ('quarantine', 'available',
                                           'reserved', 'crossmatched',
                                           'issued', 'returned')) as on_hand,
         count(*) filter (where released_uncrossmatched)    as released_uncrossmatched
    from public.blood_units
   group by component;

comment on view public.blood_unit_fate is
  'Every unit ever received, by what became of it.';
