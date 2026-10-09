-- Removes the demo patients of demo_60_patients.sql (national_id DEMO-P-*)
-- and everything recorded for them. Run by hand, like the seed.

do $remove$
declare
  v_ids uuid[];
  t record;
begin
  select array_agg(id) into v_ids from public.patients
   where national_id like 'DEMO-P-%';
  if v_ids is null then
    raise notice 'No demo patients to remove.';
    return;
  end if;

  delete from public.audit_events
   where (entity_type = 'module_episodes'
          and entity_id in (select id::text from public.module_episodes
                             where patient_id = any (v_ids)))
      or (entity_type = 'encounters'
          and entity_id in (select id::text from public.encounters
                             where patient_id = any (v_ids)));

  -- Children first, then everything else that names the patient.
  delete from public.fracture_observations where patient_id = any (v_ids);
  delete from public.fracture_fixations where patient_id = any (v_ids);
  delete from public.fractures where patient_id = any (v_ids);
  delete from public.labour_records where patient_id = any (v_ids);
  for t in
    select c.table_name from information_schema.columns c
      join information_schema.tables x
        on x.table_schema = c.table_schema and x.table_name = c.table_name
     where c.table_schema = 'public' and c.column_name = 'patient_id'
       and x.table_type = 'BASE TABLE'
       and c.table_name not in ('patients', 'encounters')
  loop
    execute format('delete from public.%I where patient_id = any ($1)', t.table_name)
      using v_ids;
  end loop;

  update public.encounters set parent_encounter_id = null, follow_up_encounter_id = null
   where patient_id = any (v_ids);
  delete from public.encounters where patient_id = any (v_ids);
  delete from public.patients where id = any (v_ids);
  raise notice 'Removed % demo patients.', cardinality(v_ids);
end
$remove$;
