-- Migration: 20260922800000_consent_withdrawal.sql
-- Description: Let a patient take back consent to share their summary.
--
-- mhpss_summary_requires_consent says a summary may exist only while consent
-- does. That is the right invariant and it was enforced the wrong way round:
-- setting consent_to_share_summary to false while a summary was on file
-- violated the constraint, so the update was refused outright. Consent stayed
-- true, the summary stayed on the chart, and the counsellor recording the
-- withdrawal got a constraint violation for their trouble.
--
-- Failing closed sounds like the safe direction and here it was not. The
-- honest action -- "she has asked me not to share that any more" -- was the
-- one the database would not accept. An action that cannot be recorded in one
-- step is an action that does not get recorded, and the summary goes on being
-- shared with a team the patient no longer agrees should read it.
--
-- So withdrawal now clears the summary in the same statement, in the guard,
-- where every path has to come through. Doing it in the app instead would
-- mean a caller has to remember to send two fields, and one caller will
-- eventually not.
--
-- The withdrawal is appended to history with who and when, and records
-- whether there was a summary to withdraw -- a patient who asks for something
-- to be unshared should leave a trace that they asked, not only that a field
-- changed.
--
-- Granting consent again does not bring the old summary back. It is gone, and
-- the counsellor writes a new one; restoring text a patient had withdrawn
-- because a flag was flipped twice is not a behaviour anybody should have to
-- reason about.
--
-- The rest of this file is 20260922300000's guard unchanged; plpgsql has no
-- way to extend a function, so the whole body is restated.
--
-- DATABASE IMPACT
--   fn mhpss_episodes_guard   create or replace: one new branch
--   trigger                   unchanged, still bound to the same function
--   schema                    no change; the check constraint stays as it is
--   RLS                       no change
--   data migration            none -- see the note below
--   breaking                  no; an update that used to fail now succeeds

create or replace function public.mhpss_episodes_guard()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'UPDATE' then
    new.updated_at := now();

    if new.status is distinct from old.status
       and not (new.status = any (case old.status
         when 'referred'       then array['engaged', 'closedDeclined', 'lostToFollowUp']
         when 'engaged'        then array['active', 'closedDeclined', 'lostToFollowUp']
         when 'active'         then array['onHold', 'closedResolved', 'closedDeclined', 'lostToFollowUp']
         when 'onHold'         then array['active', 'closedResolved', 'closedDeclined', 'lostToFollowUp']
         when 'closedResolved' then array['active']
         when 'closedDeclined' then array['active']
         when 'lostToFollowUp' then array['active', 'closedDeclined']
         else array[]::text[]
       end)) then
      raise exception 'An MHPSS episode cannot go straight from % to %.',
        old.status, new.status using errcode = 'P0001';
    end if;

    if new.status in ('closedResolved', 'closedDeclined', 'lostToFollowUp')
       and old.status not in ('closedResolved', 'closedDeclined', 'lostToFollowUp')
       and new.risk_level = 'imminent' then
      raise exception
        'This episode records an imminent risk. Reassess the risk before '
        'closing it.' using errcode = 'P0001';
    end if;

    if new.status in ('closedResolved', 'closedDeclined', 'lostToFollowUp')
       and old.status not in ('closedResolved', 'closedDeclined', 'lostToFollowUp')
       and new.ended_at is null then
      new.ended_at := now();
    end if;

    if new.status = 'active'
       and old.status in ('closedResolved', 'closedDeclined', 'lostToFollowUp') then
      new.ended_at := null;
    end if;

    if new.is_confidential is distinct from old.is_confidential then
      new.history := coalesce(new.history, '[]'::jsonb) || jsonb_build_object(
        'at', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'by', auth.uid(),
        'field', 'is_confidential',
        'from', old.is_confidential,
        'to', new.is_confidential
      );
    end if;

    -- Consent withdrawn: the summary goes with it, here rather than in the
    -- app, because this is the one place every path has to come through.
    --
    -- Until now mhpss_summary_requires_consent simply refused the update: a
    -- counsellor recording "she has asked me not to share that any more" got
    -- a constraint violation, the consent flag stayed true and the summary
    -- stayed on the chart. Failing closed sounds safe and was not -- the
    -- honest action was the one the database would not accept, so in practice
    -- it would not have been recorded at all, and the summary would have gone
    -- on being shared.
    --
    -- Clearing it is not a convenience for the client. A withdrawal that the
    -- app had to remember to accompany with a second field is a withdrawal
    -- one caller will eventually forget.
    if coalesce(old.consent_to_share_summary, false)
       and not coalesce(new.consent_to_share_summary, false) then
      new.history := coalesce(new.history, '[]'::jsonb) || jsonb_build_object(
        'at', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
        'by', auth.uid(),
        'field', 'consent_to_share_summary',
        'from', true,
        'to', false,
        'summaryWithdrawn', old.summary_for_chart is not null
      );
      new.summary_for_chart := null;
    end if;

    if new.summary_for_chart is distinct from old.summary_for_chart then
      new.summary_updated_at := now();
    end if;
  end if;
  return new;
end;
$$;

-- No data migration. No row can currently be in the state this fixes: the
-- constraint made it unreachable, which is the one mercy of having failed
-- closed.
--
-- Anyone who has consented and later asks to withdraw can now be recorded:
--   update public.mhpss_episodes
--      set consent_to_share_summary = false
--    where id = ...;
-- and the summary clears itself.
