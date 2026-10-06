-- Migration: 20261206200000_a_line_brings_only_what_all_its_patients_need.sql
-- Description: A service line's default modules are the ones every patient
-- on it needs; the rest are offered from the patient's own record.
--
-- 20261201200000 gave Orthopaedics both Orthopaedics and Physiotherapy, and
-- General Surgery Trauma. Both were too broad:
--
--   - Not every orthopaedic patient is in physiotherapy. Physiotherapy is now
--     offered when there is a reason on file - a course already running, a
--     residual limb, and (new, in the app) a fracture being treated.
--   - Not every surgical patient is a trauma patient, and Trauma does not run
--     on outpatient visits at all, so the Surgical Clinic had no module. Wound
--     care runs in clinic and on the ward, and is what surgical patients have
--     in common; Trauma is now offered when injuries are mapped on the visit
--     or on the ER visit it was admitted from (in the app).
--
-- Paediatrics, Obs & Gyne and General Medicine keep theirs. A General
-- Medicine clinic is mostly long-term follow-up, which is what Chronic
-- disease is for.
--
-- A chart already open keeps what it was opened with (20261205200000); its
-- module bar offers the line's new set.
--
-- Data, not schema. A line is changed only while it still holds exactly
-- what 20261201200000 gave it, so a change made in Settings is never
-- overwritten. The change is added to the line's history.
--
-- DATABASE IMPACT
--   data   service_lines: up to 2 rows (ORTHO, GSURG)
--   schema / RLS  no change

update public.service_lines s
   set capabilities = v.now_caps,
       history = coalesce(s.history, '[]'::jsonb) || jsonb_build_array(
         jsonb_build_object(
           'eventId', 'seed_20261206200000_' || lower(v.code),
           'timestamp', to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
           'userId', 'system', 'userName', 'System', 'action', 'update',
           'reason', v.reason,
           'changes', jsonb_build_object('capabilities', jsonb_build_object(
             'from', array_to_string(v.was_caps, ', '),
             'to', array_to_string(v.now_caps, ', ')))))
  from (values
    ('ORTHO', array['orthopaedics', 'physiotherapy'], array['orthopaedics'],
     'Physiotherapy is offered when there is a reason on file, not brought to every chart'),
    ('GSURG', array['trauma'], array['wound_care'],
     'Wound care is what surgical patients share; Trauma is offered when injuries are recorded')
  ) as v(code, was_caps, now_caps, reason)
 where lower(trim(s.code)) = lower(v.code)
   and s.capabilities = v.was_caps;
