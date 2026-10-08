-- A complaint withdrawn as entered in error is not why the patient came.
--
-- opd_visit_reasons (20261125100000) gives each visit card on the OPD board
-- the latest chief complaint of its initial assessments. It took notes
-- marked entered in error too, so a complaint written on the wrong
-- patient, and struck out, still headed that patient's card. Withdrawn
-- notes are now passed over; the one before it, if any, is the reason.

create or replace function public.opd_visit_reasons(p_encounter_ids uuid[])
returns table (encounter_id uuid, reason text)
language sql
stable
security invoker
set search_path = public
as $$
  select distinct on (e.encounter_id)
         e.encounter_id,
         trim(e.payload ->> 'chiefComplaint') as reason
    from public.clinical_entries e
   where e.encounter_id = any (p_encounter_ids)
     and e.type = 'initialAssessment'
     -- Added (20261223200004).
     and e.status is distinct from 'entered_in_error'
     and nullif(trim(e.payload ->> 'chiefComplaint'), '') is not null
   order by e.encounter_id, e.created_at desc
$$;

comment on function public.opd_visit_reasons(uuid[]) is
  'The latest non-empty chief complaint of each of the given visits, from their initialAssessment notes '
  'not withdrawn as entered in error.';

revoke execute on function public.opd_visit_reasons(uuid[]) from public, anon;
grant execute on function public.opd_visit_reasons(uuid[]) to authenticated, service_role;
