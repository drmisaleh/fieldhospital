-- The reason for each outpatient visit on the clinic board.
--
-- The board showed who and how long, not why: the reason was in the visit's
-- initialAssessment note (written by the booking dialog, the check-in and a
-- return visit filed at sign-off), which only the visit itself loaded.
-- opd_visit_reasons gives the latest non-empty chief complaint of each visit
-- asked for, in one call per board. Security invoker: the caller's row level
-- security on clinical_entries decides what it may read.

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
     and nullif(trim(e.payload ->> 'chiefComplaint'), '') is not null
   order by e.encounter_id, e.created_at desc
$$;

comment on function public.opd_visit_reasons(uuid[]) is
  'The latest non-empty chief complaint of each of the given visits, from their initialAssessment notes.';

revoke execute on function public.opd_visit_reasons(uuid[]) from public, anon;
grant execute on function public.opd_visit_reasons(uuid[]) to authenticated, service_role;
