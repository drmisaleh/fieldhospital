-- Migration: 20261231300000_a_visits_complaints_are_corrected.sql
-- Description: A clinician corrects what the desk recorded as the visit's
-- complaints (docs/presenting-complaints-design.md, phase 4).
--
-- 1. set_encounter_complaints replaces a visit's complaints, as
--    start_er_visit writes them (_write_encounter_complaints), recomposes
--    encounters.chief_complaint and adds the ticked modules the new
--    complaints add (_add_complaint_modules). It needs edit_encounter, and
--    a closed visit is not changed. The change is in the visit's audit
--    trail, as the line that every reader may see: the line already keeps
--    a confidential complaint unnamed.
--
-- 2. A correction never puts back a module a clinician took off the chart:
--    _add_complaint_modules now skips a module whose source is 'removed',
--    as the service line and the patient record already do.
--
-- DATABASE IMPACT
--   func    set_encounter_complaints   new; definer, edit_encounter
--   func    _add_complaint_modules     redefined from 20261231200000
--   schema / RLS  no change
--   breaking  none

-- ---------------------------------------------------------------------------
-- 1. The modules the complaints add, never one taken off
-- ---------------------------------------------------------------------------
create or replace function public._add_complaint_modules(
  p_encounter uuid,
  p_modules jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc     public.encounters%rowtype;
  v_gender  public.gender;
  v_add     text[];
  v_sources jsonb;
  v_key     text;
begin
  select * into v_enc from public.encounters where id = p_encounter;
  if not found then
    return;
  end if;
  select gender into v_gender from public.patients where id = v_enc.patient_id;
  v_sources := coalesce(v_enc.module_sources, '{}'::jsonb);

  select coalesce(array_agg(distinct m.key), '{}')
    into v_add
    from jsonb_array_elements_text(
           case when jsonb_typeof(p_modules) = 'array' then p_modules else '[]'::jsonb end
         ) as asked(key)
    join public.clinical_modules m on m.key = asked.key
   where m.is_active
     and v_enc.type::text = any (m.services)
     and (cardinality(m.genders) = 0
          or v_gender = any (m.genders)
          or v_gender = 'other')
     and m.key <> 'mhpss'
     and coalesce(v_sources ->> m.key, '') <> 'removed'
     and exists (
       select 1
         from public.encounter_complaints ec
         join public.presenting_complaint_modules pcm
           on pcm.complaint_code = ec.complaint_code
        where ec.encounter_id = p_encounter
          and pcm.module_key = m.key
          and pcm.mode = 'attach'
     )
     and not (m.key = any (coalesce(v_enc.modules, '{}')));

  if cardinality(v_add) = 0 then
    return;
  end if;

  foreach v_key in array v_add loop
    v_sources := v_sources || jsonb_build_object(v_key, 'complaint');
  end loop;

  update public.encounters
     set modules = coalesce(modules, '{}') || v_add,
         module_sources = v_sources
   where id = p_encounter;
end;
$$;

revoke all on function public._add_complaint_modules(uuid, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Correcting a visit's complaints
-- ---------------------------------------------------------------------------
create or replace function public.set_encounter_complaints(
  p_encounter uuid,
  p_complaints jsonb,
  p_modules jsonb default '[]'::jsonb
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid    uuid := auth.uid();
  v_before text;
  v_line   text;
  v_name   text;
begin
  if v_uid is null or not public.has_permission('edit_encounter') then
    raise exception 'Correcting a visit''s complaints requires the edit_encounter permission.'
      using errcode = '42501';
  end if;

  select chief_complaint into v_before from public.encounters where id = p_encounter;
  if not found then
    raise exception 'That visit was not found.' using errcode = 'P0002';
  end if;
  if public.encounter_is_closed(p_encounter) then
    raise exception 'This visit is closed, so its complaints are no longer changed. Revert the discharge to reopen it.'
      using errcode = 'check_violation';
  end if;
  if jsonb_typeof(p_complaints) is distinct from 'array' then
    raise exception 'The complaints are a list.' using errcode = '22023';
  end if;

  v_line := public._write_encounter_complaints(p_encounter, p_complaints);
  update public.encounters set chief_complaint = v_line where id = p_encounter;
  perform public._add_complaint_modules(p_encounter, p_modules);

  if v_before is distinct from v_line then
    select name into v_name from public.profiles where id = v_uid;
    insert into public.audit_events
      (entity_type, entity_id, event_id, occurred_at, user_id, user_name,
       action, reason, changes)
    values
      ('encounters', p_encounter::text, 'complaints_' || gen_random_uuid()::text, now(),
       v_uid::text, coalesce(v_name, ''), 'complaints', 'Presenting complaint corrected',
       jsonb_build_object('chief_complaint', jsonb_build_object('from', v_before, 'to', v_line)));
  end if;

  return v_line;
end;
$$;

comment on function public.set_encounter_complaints(uuid, jsonb, jsonb) is
  'Replaces a visit''s complaints with [{code, detail}], recomposes its line and '
  'adds the ticked modules they add. edit_encounter; not on a closed visit.';

revoke all on function public.set_encounter_complaints(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.set_encounter_complaints(uuid, jsonb, jsonb) to authenticated;
