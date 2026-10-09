-- A patient is found by any code they carry: their MRN, an MRN retired by a
-- merge, their alias, or a casualty tag on one of their visits.
--
-- The band, the tubes, the blood units and an MCI tag each carry one of
-- these, and some outlive the record they were printed for (a merged
-- record's MRN, an identified patient's alias). find_patients_by_code
-- answers "whose is this?" for a scan or a typed code, and always with the
-- record that is open now: a merged record's codes lead to its survivor.
--
-- It runs as the caller, so it finds only patients they may see. More than
-- one row means the code is ambiguous (a paper tag reused across incidents);
-- the screen shows them all rather than choosing.

create or replace function public.find_patients_by_code(p_code text)
returns table (patient_id uuid, matched_by text, matched_value text)
language sql
stable
security invoker
set search_path = public
as $$
  with q as (
    select upper(trim(p_code)) as code,
           regexp_replace(p_code, '[\s-]', '', 'g') as digits,
           -- "Unknown 154", "UNKNOWN-0154" and "unknown0154" are one alias.
           case when upper(trim(p_code)) ~ '^UNKNOWN[\s-]*[0-9]+$'
                then 'UNKNOWN ' || lpad(ltrim(substring(upper(trim(p_code)) from '[0-9]+$'), '0'),
                                        greatest(4, length(ltrim(substring(upper(trim(p_code)) from '[0-9]+$'), '0'))), '0')
           end as alias
  ),
  found as (
    -- The record's own MRN; a merged record answers with its survivor.
    select coalesce(case when p.is_merged then p.merged_into_id end, p.id) as patient_id,
           case when p.is_merged then 'retired_mrn' else 'mrn' end as matched_by,
           p.mrn as matched_value, 1 as rank
      from public.patients p, q
     where nullif(trim(p_code), '') is not null and p.mrn = q.digits
    union all
    select i.patient_id, i.kind, i.value, case i.kind when 'retired_mrn' then 2 else 3 end
      from public.patient_identifiers i, q
     where i.kind in ('alias', 'retired_mrn')
       and (upper(i.value) = q.code or upper(i.value) = q.alias
            or (i.kind = 'retired_mrn' and i.value = q.digits))
    union all
    select e.patient_id, 'casualty_tag', e.casualty_tag, 4
      from public.encounters e, q
     where nullif(trim(p_code), '') is not null
       and upper(trim(e.casualty_tag)) = q.code
  )
  select distinct on (f.patient_id) f.patient_id, f.matched_by, f.matched_value
    from found f
    join public.patients p on p.id = f.patient_id and not p.is_merged
   order by f.patient_id, f.rank;
$$;

revoke execute on function public.find_patients_by_code(text) from public, anon;
grant execute on function public.find_patients_by_code(text) to authenticated;

comment on function public.find_patients_by_code(text) is
  'Whose is this code: MRN, retired MRN, alias or casualty tag. Runs as the '
  'caller; a merged record''s codes lead to its survivor.';

notify pgrst, 'reload schema';
