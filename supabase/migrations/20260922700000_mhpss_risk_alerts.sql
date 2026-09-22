-- Migration: 20260922700000_mhpss_risk_alerts.sql
-- Description: Tell somebody when a patient becomes an imminent risk --
-- without the alert itself disclosing what a hidden episode was hidden for.
--
-- Everything else in this schema protects the narrative and lets the danger
-- through. This is the point where those two rules meet in one statement: an
-- alert is a disclosure, and an alert about a confidential episode discloses
-- the episode to everybody it reaches.
--
-- So the recipients depend on whether the episode is hidden.
--
--   An ordinary episode:  MHPSS, plus the clinicians on duty. The night
--                         nurse is the person this exists for.
--   A confidential one:   MHPSS, plus the named safety contact and nobody
--                         else. This is exactly what the safety contact is
--                         for -- the constraint that requires one before a
--                         risky episode may be hidden exists so that this
--                         branch always has somebody to write to.
--
-- The body of the alert is the same either way and names no concern: "this
-- patient is at imminent risk, open the chart". What is wrong is on the chart
-- for whoever may see it, and an inbox is read over shoulders.
--
-- Fires on the transition INTO imminent, not on every update, so correcting
-- an unrelated field on an already-imminent episode does not re-alert. The
-- dedupe key is the episode and the transition, so a risk that resolves and
-- returns a week later is a new alert -- which is the intent.
--
-- DATABASE IMPACT
--   fn      notify_on_mhpss_risk   new
--   trigger mhpss_episodes_risk_alert  after update on mhpss_episodes
--   schema                         no change
--   RLS                            no change
--   data migration                 none
--   breaking                       no

create or replace function public.notify_on_mhpss_risk()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient    text;
  v_recipients uuid[];
begin
  -- Only the transition into imminent.
  if new.risk_level <> 'imminent'
     or coalesce(old.risk_level, '') = 'imminent' then
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;
  v_patient := coalesce(nullif(trim(v_patient), ''), 'a patient');

  if new.is_confidential then
    -- The safety contact alone, plus MHPSS. Widening this would announce a
    -- hidden episode to every clinician on duty, which is the disclosure the
    -- hiding exists to prevent.
    v_recipients := public.users_with_permission('record_mhpss_session');
    if new.safety_contact_id is not null then
      v_recipients := v_recipients || new.safety_contact_id;
    end if;
  else
    v_recipients := public.users_with_permission('record_mhpss_session')
                 || public.responders_with_permission('enter_progress_note');
  end if;

  -- De-duplicate: somebody may hold both permissions, and notify_users
  -- appends the recipient id to the dedupe key rather than collapsing them.
  select coalesce(array_agg(distinct r), '{}'::uuid[])
    into v_recipients
    from unnest(v_recipients) as r
   where r is not null;

  if array_length(v_recipients, 1) is null then
    return new;
  end if;

  perform public.notify_users(
    p_recipients    => v_recipients,
    p_category      => 'mhpss_risk',
    p_severity      => 'critical',
    p_title         => 'Imminent risk: ' || v_patient,
    -- Says nothing about the concern. An inbox is read over shoulders, and
    -- what is wrong is on the chart for whoever may see it.
    p_body          => 'An MHPSS assessment has recorded an imminent risk. '
                       || 'Open the chart.',
    p_dedupe_suffix => new.id::text || ':imminent:'
                       || to_char(now(), 'YYYY-MM-DD"T"HH24:MI'),
    p_patient_id    => new.patient_id,
    p_encounter_id  => new.opened_encounter_id,
    p_source_table  => 'mhpss_episodes',
    p_source_id     => new.id,
    p_action_route  => '/patients/' || new.patient_id::text
  );

  return new;
end;
$$;

drop trigger if exists mhpss_episodes_risk_alert on public.mhpss_episodes;
create trigger mhpss_episodes_risk_alert
  after update on public.mhpss_episodes
  for each row execute function public.notify_on_mhpss_risk();

grant execute on function public.notify_on_mhpss_risk() to authenticated;

comment on function public.notify_on_mhpss_risk() is
  'Alerts on the transition into imminent risk. Recipients narrow to the '
  'named safety contact when the episode is confidential: an alert is a '
  'disclosure, and a wide one would announce the episode that hiding exists '
  'to conceal.';
