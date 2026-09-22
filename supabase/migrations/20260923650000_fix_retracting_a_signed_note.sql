-- Migration: 20260923650000_fix_retracting_a_signed_note.sql
-- Description: mark_note_entered_in_error() could not retract a signed note --
-- which is the only kind of note it exists for.
--
-- 20260923200000 added this constraint, meaning well:
--
--   check ((status = 'signed') = (signed_at is not null and signed_by_id is not null))
--
-- "A signed note has a signer and a time, and an unsigned one has neither.
-- Half a signature is not evidence of anything." The first half is right. The
-- second half is wrong, and the equality ties them together.
--
-- Retracting a signed note moves status to 'entered_in_error' and leaves
-- signed_at and signed_by_id exactly where they were -- correctly, because the
-- record should go on showing who attested to the thing that was later
-- withdrawn. The constraint then reads (false) = (true) and refuses the
-- update. So every signed note in the system has been unretractable since
-- Phase 0, and mark_note_entered_in_error has only ever worked on drafts.
--
-- That left a signed note with no correction path at all until addenda landed
-- in 20260923500000, and no way to withdraw one even now -- an addendum
-- appends, it does not retract. A note written on the wrong patient could not
-- be taken back.
--
-- Found by the Phase 4c cosign work, which retracted a signed note to check it
-- left the cosign queue. The Phase 0 verification had exercised
-- mark_note_entered_in_error only far enough to see it refuse a blank reason.
-- A refusal firing is not the same as the success path working.
--
-- The rule restated as an implication rather than an equality:
--
--   draft            -> no signature      (a forged one would be a lie)
--   signed           -> a full signature  (the original intent)
--   entered_in_error -> whatever it had when it was withdrawn
--
-- DATABASE IMPACT
--   constraint  clinical_entries_signature_complete  replaced
--   data        none; no row can currently violate either form
--   breaking    none -- this only permits a transition that was meant to work

alter table public.clinical_entries
  drop constraint if exists clinical_entries_signature_complete;

alter table public.clinical_entries
  add constraint clinical_entries_signature_complete
  check (
    (status = 'draft'  and signed_at is null and signed_by_id is null)
    or (status = 'signed' and signed_at is not null and signed_by_id is not null)
    -- A retracted note keeps whatever signature it had. It may have none, if
    -- it was still a draft when it was withdrawn.
    or status = 'entered_in_error'
  );

comment on constraint clinical_entries_signature_complete on public.clinical_entries is
  'A draft carries no signature and a signed note carries a whole one. A '
  'retracted note keeps whatever it had: withdrawing a statement does not '
  'unmake the fact that somebody attested to it.';

-- ---------------------------------------------------------------------------
-- Assertions
-- ---------------------------------------------------------------------------

do $$
declare
  v_def text;
begin
  select pg_get_constraintdef(oid) into v_def
    from pg_constraint where conname = 'clinical_entries_signature_complete';

  if v_def is null then
    raise exception 'the signature constraint did not survive the migration';
  end if;

  -- The equality form is the bug. If it ever comes back, so does the failure.
  if v_def like '%= (%signed_at IS NOT NULL%' then
    raise exception
      'the signature constraint is an equality again; a signed note cannot be retracted';
  end if;

  if v_def not like '%entered_in_error%' then
    raise exception 'the constraint does not allow for a retracted note';
  end if;
end $$;
