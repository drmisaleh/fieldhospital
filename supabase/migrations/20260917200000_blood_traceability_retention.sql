-- Migration: 20260917200000_blood_traceability_retention.sql
-- Description: The traceability chain is kept for thirty years, and nothing
-- in it can be deleted.
--
-- A unit's history is only answerable while every link survives. Phase 6 made
-- lookback a query - donor to donation to unit to recipient - and then left
-- two links deletable: blood_donors and blood_donations were written with a
-- `for all` policy, so anyone holding manage_blood_bank could remove a donor
-- and silently destroy the provenance of every unit that donor ever gave. The
-- units would still be there. Nothing would say where they came from.
--
-- So the chain is closed:
--   - Deleting a donor, a donation or a unit is refused outright. The ledger
--     and the crossmatches already refuse it (20260916400000, 20260916600000);
--     this is the rest of the chain.
--   - A donor who should not be called again is deferred permanently, not
--     deleted. That keeps the reason, which is the part worth having, and a
--     donor entered by mistake is deferred with that as the reason.
--   - The write policies are narrowed to insert and update, so a delete is
--     refused by policy before it reaches the trigger. The trigger stays as
--     the backstop, because a policy protects the application's role and a
--     trigger protects everybody.
--
-- Thirty years is the retention this is built to. Nothing here expires
-- anything: the period is recorded so that whoever builds the archive knows
-- what they are archiving to, and so that nobody shortens it by accident.

create or replace function public.blood_traceability_retention()
returns interval language sql immutable as $$ select interval '30 years' $$;

comment on function public.blood_traceability_retention() is
  'How long the donor, donation, unit and event chain is kept: 30 years. Nothing in it is deleted before then, or by this database at all.';

-- ---------------------------------------------------------------------------
-- 1. Nothing in the chain is deleted
-- ---------------------------------------------------------------------------
create or replace function public.blood_chain_is_kept()
returns trigger
language plpgsql
as $$
begin
  raise exception
    'A % cannot be deleted: the donor, donation and unit chain is kept for %. '
    'Defer a donor permanently instead, or discard a unit with a reason.',
    tg_argv[0], public.blood_traceability_retention()
    using errcode = '42501';
end;
$$;

drop trigger if exists blood_donors_are_kept on public.blood_donors;
create trigger blood_donors_are_kept
  before delete on public.blood_donors
  for each row execute function public.blood_chain_is_kept('donor');

drop trigger if exists blood_donations_are_kept on public.blood_donations;
create trigger blood_donations_are_kept
  before delete on public.blood_donations
  for each row execute function public.blood_chain_is_kept('donation');

drop trigger if exists blood_units_are_kept on public.blood_units;
create trigger blood_units_are_kept
  before delete on public.blood_units
  for each row execute function public.blood_chain_is_kept('blood unit');

-- ---------------------------------------------------------------------------
-- 2. And a delete is refused before it gets that far
-- ---------------------------------------------------------------------------
-- `for all` covered delete as well as insert and update. Narrowed, so the
-- application's role is told no by policy; the triggers above then catch
-- anyone the policy does not apply to.
drop policy if exists blood_donors_write on public.blood_donors;
drop policy if exists blood_donors_insert on public.blood_donors;
create policy blood_donors_insert on public.blood_donors
  for insert with check (public.has_permission('manage_blood_bank'));
drop policy if exists blood_donors_update on public.blood_donors;
create policy blood_donors_update on public.blood_donors
  for update using (public.has_permission('manage_blood_bank'))
  with check (public.has_permission('manage_blood_bank'));

drop policy if exists blood_donations_write on public.blood_donations;
drop policy if exists blood_donations_insert on public.blood_donations;
create policy blood_donations_insert on public.blood_donations
  for insert with check (public.has_permission('manage_blood_bank'));
drop policy if exists blood_donations_update on public.blood_donations;
create policy blood_donations_update on public.blood_donations
  for update using (public.has_permission('manage_blood_bank'))
  with check (public.has_permission('manage_blood_bank'));

comment on table public.blood_donors is
  'The walking donor panel. Personal data: readable only with manage_blood_bank. Never deleted - a donor who should not be called again is deferred permanently.';

comment on table public.blood_donations is
  'One collection from one donor. Never deleted: it is the middle link of the lookback chain.';
