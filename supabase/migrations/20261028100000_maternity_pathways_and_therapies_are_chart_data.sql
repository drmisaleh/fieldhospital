-- Migration: 20261028100000_maternity_pathways_and_therapies_are_chart_data.sql
-- Description: Maternity, the surgical pathways and the therapies are read
-- with the chart; the physiotherapy and MHPSS teams read their own caseload.
--
-- These were the last clinical tables any active user could read, and the
-- app streamed six of them to every device at sign-in: current pregnancies,
-- open labours, stoma and amputation pathways, and the physiotherapy and
-- MHPSS caseloads. 20261025100000-20261027100000 closed the rest of the
-- chart; this closes these and the records that hang off them.
--
--   maternity      pregnancies, antenatal_visits, deliveries, newborns,
--                  labour_records, partograph_observations      chart only
--   pathways       stoma_pathways, stoma_observations,
--                  stump_pathways, stump_observations            chart only
--   physiotherapy  physio_episodes, physio_sessions, physio_goals
--                  chart, or the physio team (access_physio_portal,
--                  record_physio_session)
--   MHPSS          mhpss_episodes, mhpss_sessions, mhpss_safety_plans
--                  chart, or the MHPSS team (access_mhpss_portal,
--                  record_mhpss_session) - and, as before, a confidential
--                  episode only with the seal or as its safety contact
--   groups         therapy_group_attendance: chart, or either team, on top
--                  of the existing per-discipline rule
--
-- The two teams keep a branch of their own, as the bench departments did for
-- their orders (20261026100000): the MHPSS design already provides for a
-- clerk who books contacts without reading a word of counselling, and that
-- clerk needs the caseload without the rest of the chart.
--
-- The Pathways portal reads all six caseloads, MHPSS and maternity included,
-- and is gated on access_inpatient_portal. Letting that permission open them
-- would hand pregnancies and psychosocial caseloads to anyone who can see
-- the ward census, so the Pathways portal shows them only with the chart.
-- Every seeded role with inpatient access holds it (20261024100000).
--
-- Untouched: mhpss_session_notes and mhpss_note_access_log, which are sealed
-- more tightly than this already, and therapy_group_sessions, which holds a
-- group's date, place and facilitator but no patient.
--
-- No view reads these tables. The invoker functions that do are the
-- maternity guards (written through by clinicians) and record_mhpss_contact /
-- add_group_attendee (by the therapy teams), whose callers keep access.
--
-- DATABASE IMPACT
--   RLS            17 select policies narrowed
--   schema / data  no change
--   breaking       roles without view_patient_chart (seed: labTech,
--                  xrayTech) read none of these, by design

-- ---------------------------------------------------------------------------
-- 1. Maternity and the surgical pathways: the chart's
-- ---------------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array[
    'pregnancies', 'antenatal_visits', 'deliveries', 'newborns',
    'labour_records', 'partograph_observations',
    'stoma_pathways', 'stoma_observations',
    'stump_pathways', 'stump_observations'
  ] loop
    execute format(
      'alter policy %I on public.%I using '
      '(public.is_active_user() and public.has_permission(''view_patient_chart''))',
      t || '_select', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Physiotherapy: the chart's, and the physio team's
-- ---------------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['physio_episodes', 'physio_sessions', 'physio_goals'] loop
    execute format(
      'alter policy %I on public.%I using ('
      '  public.is_active_user()'
      '  and ((select public.has_permission(''view_patient_chart''))'
      '       or (select public.has_permission(''access_physio_portal''))'
      '       or (select public.has_permission(''record_physio_session''))))',
      t || '_select', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 3. MHPSS: the chart's, and the MHPSS team's, and the seal still holds
--
-- Each policy is the one 20260922300000 wrote, with the team check added.
-- ---------------------------------------------------------------------------
alter policy mhpss_episodes_select on public.mhpss_episodes
  using (
    public.is_active_user()
    and ((select public.has_permission('view_patient_chart'))
         or (select public.has_permission('access_mhpss_portal'))
         or (select public.has_permission('record_mhpss_session')))
    and (not is_confidential
         or public.has_permission_strict('read_mhpss_note')
         or safety_contact_id = auth.uid())
  );

alter policy mhpss_sessions_select on public.mhpss_sessions
  using (
    public.is_active_user()
    and ((select public.has_permission('view_patient_chart'))
         or (select public.has_permission('access_mhpss_portal'))
         or (select public.has_permission('record_mhpss_session')))
    and exists (
      select 1 from public.mhpss_episodes e
       where e.id = mhpss_sessions.episode_id
         and (not e.is_confidential
              or public.has_permission_strict('read_mhpss_note')
              or e.safety_contact_id = auth.uid()))
  );

alter policy mhpss_safety_plans_select on public.mhpss_safety_plans
  using (
    public.is_active_user()
    and ((select public.has_permission('view_patient_chart'))
         or (select public.has_permission('access_mhpss_portal'))
         or (select public.has_permission('record_mhpss_session')))
    and exists (
      select 1 from public.mhpss_episodes e
       where e.id = mhpss_safety_plans.episode_id
         and (not e.is_confidential
              or public.has_permission_strict('read_mhpss_note')
              or e.safety_contact_id = auth.uid()))
  );

-- ---------------------------------------------------------------------------
-- 4. Group attendance: either team, or the chart, on top of its own rule
-- ---------------------------------------------------------------------------
alter policy therapy_group_attendance_select on public.therapy_group_attendance
  using (
    public.is_active_user()
    and ((select public.has_permission('view_patient_chart'))
         or (select public.has_permission('access_physio_portal'))
         or (select public.has_permission('record_physio_session'))
         or (select public.has_permission('access_mhpss_portal'))
         or (select public.has_permission('record_mhpss_session')))
    and (exists (
           select 1 from public.therapy_group_sessions g
            where g.id = therapy_group_attendance.group_session_id
              and g.discipline = 'physio')
         or public.has_permission_strict('read_mhpss_note')
         or exists (
           select 1 from public.mhpss_episodes e
            where e.id = therapy_group_attendance.episode_id
              and e.safety_contact_id = auth.uid()))
  );

-- ---------------------------------------------------------------------------
-- 5. Assertion
-- ---------------------------------------------------------------------------
do $$
declare
  v_open text;
begin
  select string_agg(tablename || '.' || policyname, ', ') into v_open
    from pg_policies
   where schemaname = 'public'
     and tablename in (
       'pregnancies', 'antenatal_visits', 'deliveries', 'newborns',
       'labour_records', 'partograph_observations',
       'stoma_pathways', 'stoma_observations', 'stump_pathways', 'stump_observations',
       'physio_episodes', 'physio_sessions', 'physio_goals',
       'mhpss_episodes', 'mhpss_sessions', 'mhpss_safety_plans',
       'therapy_group_attendance')
     and cmd in ('SELECT', 'ALL')
     and qual not like '%view_patient_chart%';
  if v_open is not null then
    raise exception 'Still readable without view_patient_chart: %', v_open;
  end if;

  -- The seal must survive the rewrite.
  if not exists (
    select 1 from pg_policies
     where schemaname = 'public' and tablename = 'mhpss_episodes'
       and policyname = 'mhpss_episodes_select'
       and qual like '%read_mhpss_note%' and qual like '%is_confidential%'
  ) then
    raise exception 'mhpss_episodes_select lost the confidentiality seal.';
  end if;
end $$;
