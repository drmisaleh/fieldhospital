-- merge_mci_patient repointed a hand-kept list of tables and asserted only
-- two of them. Eight patient-linked tables added since (pregnancies,
-- labour_records, deliveries, newborns, patient_blood_groups, lab_results,
-- stoma_pathways, stump_pathways, plus fluid_records and the blood MTP and
-- unit-event tables) were never added, so a merge reported success and left
-- the obstetric record, the ABO/RhD result and the lab results attached to
-- the tombstoned source. The function now also sweeps every uuid column
-- named patient_id, mother_patient_id or reserved_for_patient_id in the
-- public schema and refuses to commit while any of them still references
-- the source. Body otherwise unchanged from 20260923100000.

create or replace function public.merge_mci_patient(
  p_source_id uuid,
  p_target_id uuid,
  p_notes     text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_source              record;
  v_target              record;
  v_user_name           text;
  v_encounters_count    int := 0;
  v_vitals_count        int := 0;
  v_transfusions_count  int := 0;
  v_surgeries_count     int := 0;
  v_actions_count       int := 0;
  v_effective_tag       text;
  v_therapy_count       int := 0;
  v_col                 record;
  v_left_behind         boolean;
begin
  -- Validate caller permission (allow merge_patient or create_encounter)
  if not (
    public.has_permission('merge_patient') or
    public.has_permission('create_encounter')
  ) then
    raise exception 'Permission denied: Requires merge_patient or create_encounter to merge records';
  end if;

  if p_source_id = p_target_id then
    raise exception 'Source patient and target patient must be distinct';
  end if;

  -- Lock and retrieve source and target patients
  select * into v_source from public.patients where id = p_source_id for update;
  if not found then
    raise exception 'Source patient % not found', p_source_id;
  end if;

  select * into v_target from public.patients where id = p_target_id for update;
  if not found then
    raise exception 'Target patient % not found', p_target_id;
  end if;

  if v_source.is_merged then
    raise exception 'Source patient % has already been merged into %', p_source_id, v_source.merged_into_id;
  end if;

  -- The target has to be a record somebody can still open. Merging onto a
  -- tombstone moves this patient's whole chart somewhere the directory hides,
  -- and there is no unmerge to get it back. Name the survivor and stop: this
  -- is irreversible, so redirecting it to a record the operator did not choose
  -- is not something to do on their behalf.
  if v_target.is_merged then
    raise exception
      'Target patient % has itself been merged into %; merge into that record instead',
      p_target_id, v_target.merged_into_id
      using errcode = '23514';
  end if;

  -- Resolve authenticated caller user name from auth.users and public.profiles
  select coalesce(p.name, u.raw_user_meta_data->>'full_name', u.email, 'Staff')
    into v_user_name
    from auth.users u
    left join public.profiles p on p.id = u.id
   where u.id = auth.uid();

  v_user_name := coalesce(v_user_name, 'Staff');

  -- 1. Encounters
  update public.encounters
     set patient_id = p_target_id
   where patient_id = p_source_id;
  get diagnostics v_encounters_count = row_count;

  -- 2. Vitals & Anthropometrics
  update public.vitals
     set patient_id = p_target_id
   where patient_id = p_source_id;
  get diagnostics v_vitals_count = row_count;

  update public.anthropometrics
     set patient_id = p_target_id
   where patient_id = p_source_id;

  -- 3. Clinical entries & Diagnoses
  update public.clinical_entries
     set patient_id = p_target_id
   where patient_id = p_source_id;

  update public.diagnoses
     set patient_id = p_target_id
   where patient_id = p_source_id;

  -- Plans (plans / clinical_plans)
  if to_regclass('public.plans') is not null then
    execute 'update public.plans set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.clinical_plans') is not null then
    execute 'update public.clinical_plans set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  -- 4. Actions (Labs, Imaging, Orders)
  update public.actions
     set patient_id = p_target_id
   where patient_id = p_source_id;
  get diagnostics v_actions_count = row_count;

  -- 5. Prescriptions & Medication Administrations
  if to_regclass('public.medication_orders') is not null then
    execute 'update public.medication_orders set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.prescriptions') is not null then
    execute 'update public.prescriptions set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.medication_administration') is not null then
    execute 'update public.medication_administration set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.medication_occurrences') is not null then
    execute 'update public.medication_occurrences set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.dispense_events') is not null then
    execute 'update public.dispense_events set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  -- 6. Transfusions & Blood Bank links
  if to_regclass('public.transfusion_observations') is not null then
    execute 'update public.transfusion_observations set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
    get diagnostics v_transfusions_count = row_count;
  end if;
  if to_regclass('public.transfusions') is not null then
    execute 'update public.transfusions set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.blood_crossmatches') is not null then
    execute 'update public.blood_crossmatches set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.blood_units') is not null then
    execute 'update public.blood_units set reserved_for_patient_id = $1 where reserved_for_patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  -- 7. Surgical Dossiers & Procedures
  if to_regclass('public.surgery_procedures') is not null then
    execute 'update public.surgery_procedures set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
    get diagnostics v_surgeries_count = row_count;
  end if;
  if to_regclass('public.who_surgical_checklists') is not null then
    execute 'update public.who_surgical_checklists set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.anesthesia_records') is not null then
    execute 'update public.anesthesia_records set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.perioperative_nurse_records') is not null then
    execute 'update public.perioperative_nurse_records set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.pacu_records') is not null then
    execute 'update public.pacu_records set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  -- 8. Triage events & notifications
  if to_regclass('public.triage_events') is not null then
    execute 'update public.triage_events set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.notifications') is not null then
    execute 'update public.notifications set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  -- 8b. Rehabilitation and psychosocial records
  --
  -- Added when physiotherapy and MHPSS shipped. Not hypothetical: an
  -- unidentified casualty given psychological first aid in the ER, later
  -- named and merged, is a core MHPSS workflow -- the outreach after a mass
  -- casualty is exactly when nobody yet knows who anyone is.
  --
  -- mhpss_session_notes is absent from this list on purpose. It carries no
  -- patient_id at all, only session_id, so the notes follow their contacts
  -- without being touched and a partial merge cannot orphan a narrative.
  -- That is the payoff of the denormalisation this schema deliberately did
  -- NOT do.
  if to_regclass('public.physio_episodes') is not null then
    execute 'update public.physio_episodes set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
    get diagnostics v_therapy_count = row_count;
  end if;
  if to_regclass('public.physio_sessions') is not null then
    execute 'update public.physio_sessions set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.physio_goals') is not null then
    execute 'update public.physio_goals set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.mhpss_episodes') is not null then
    execute 'update public.mhpss_episodes set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.mhpss_sessions') is not null then
    execute 'update public.mhpss_sessions set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.mhpss_safety_plans') is not null then
    execute 'update public.mhpss_safety_plans set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;
  if to_regclass('public.mhpss_note_access_log') is not null then
    execute 'update public.mhpss_note_access_log set patient_id = $1 where patient_id = $2'
      using p_target_id, p_source_id;
  end if;

  -- 8c. Everything else that points at a patient
  --
  -- The list above was written table by table and fell behind: pregnancies,
  -- labour and delivery records, newborns, the blood-group typing, lab
  -- results and the stoma and stump pathways all arrived after it and were
  -- never added, so a merge moved the encounters and left the obstetric
  -- record, the ABO result and the lab results on the tombstone. The catalog
  -- knows every column that references a patient; walk it, so the next
  -- clinical table cannot be forgotten either. Rows the sections above
  -- already moved no longer match and are untouched.
  for v_col in
    select c.table_name, c.column_name
      from information_schema.columns c
      join information_schema.tables t
        on t.table_schema = c.table_schema and t.table_name = c.table_name
     where c.table_schema = 'public'
       and t.table_type = 'BASE TABLE'
       and c.data_type = 'uuid'
       and c.column_name in ('patient_id', 'mother_patient_id', 'reserved_for_patient_id')
       and c.table_name <> 'patients'
     order by c.table_name, c.column_name
  loop
    execute format(
      'update public.%I set %I = $1 where %I = $2',
      v_col.table_name, v_col.column_name, v_col.column_name
    ) using p_target_id, p_source_id;
  end loop;

  -- 9. Preserve disaster casualty tag / label on target patient for wristband forensics
  v_effective_tag := coalesce(v_source.unidentified_label, nullif(trim(v_source.name), ''));
  if v_effective_tag is not null and (v_target.unidentified_label is null or v_target.unidentified_label = '') then
    update public.patients
       set unidentified_label = v_effective_tag,
           updated_at = now()
     where id = p_target_id;
  end if;

  -- 10. Backfill target patient details from source (blood_group, allergies, phone numbers)
  update public.patients
     set blood_group = coalesce(v_target.blood_group, v_source.blood_group),
         allergies = case
           when v_target.allergies is null or trim(v_target.allergies) = '' then v_source.allergies
           when v_source.allergies is not null and trim(v_source.allergies) <> '' and (v_target.allergies is null or v_target.allergies not like '%' || v_source.allergies || '%')
             then coalesce(v_target.allergies || '; ', '') || v_source.allergies
           else v_target.allergies
         end,
         phone_numbers = array(
           select distinct unnest(coalesce(v_target.phone_numbers, '{}'::text[]) || coalesce(v_source.phone_numbers, '{}'::text[]))
         ),
         updated_at = now()
   where id = p_target_id;

  -- 11. Soft-deactivate source patient as merged
  update public.patients
     set is_merged = true,
         merged_into_id = p_target_id,
         merged_at = now(),
         merged_by_id = auth.uid(),
         merge_notes = p_notes,
         updated_at = now()
   where id = p_source_id;

  -- 11b. Nothing may be left behind
  --
  -- A silently skipped repoint is worse than a failed merge: the source
  -- record is marked merged and the rows that did not move become invisible
  -- to both charts. Check every patient-referencing column the catalog
  -- knows, not a hand-kept list, and roll the whole thing back if any row
  -- still points at the source.
  for v_col in
    select c.table_name, c.column_name
      from information_schema.columns c
      join information_schema.tables t
        on t.table_schema = c.table_schema and t.table_name = c.table_name
     where c.table_schema = 'public'
       and t.table_type = 'BASE TABLE'
       and c.data_type = 'uuid'
       and c.column_name in ('patient_id', 'mother_patient_id', 'reserved_for_patient_id')
       and c.table_name <> 'patients'
  loop
    execute format(
      'select exists (select 1 from public.%I where %I = $1)',
      v_col.table_name, v_col.column_name
    ) into v_left_behind using p_source_id;
    if v_left_behind then
      raise exception 'Merge incomplete: %.% still references the source patient %.',
        v_col.table_name, v_col.column_name, p_source_id
        using errcode = 'P0001';
    end if;
  end loop;

  -- 12. Insert into audit_events if table exists
  if to_regclass('public.audit_events') is not null then
    insert into public.audit_events (
      entity_type,
      entity_id,
      event_id,
      occurred_at,
      user_id,
      user_name,
      action,
      reason,
      changes
    ) values (
      'patient',
      p_source_id::text,
      gen_random_uuid()::text,
      now(),
      coalesce(auth.uid()::text, ''),
      coalesce(v_user_name, 'Staff'),
      'patient_merged',
      coalesce(p_notes, 'MCI casualty record reconciliation'),
      jsonb_build_object(
        'source_id', p_source_id,
        'source_name', v_source.name,
        'target_id', p_target_id,
        'target_name', v_target.name,
        'encounters_moved', v_encounters_count,
        'vitals_moved', v_vitals_count,
        'actions_moved', v_actions_count,
        'transfusions_moved', v_transfusions_count,
        'surgeries_moved', v_surgeries_count
      )
    );
  end if;

  return jsonb_build_object(
    'success', true,
    'source_patient_id', p_source_id,
    'target_patient_id', p_target_id,
    'encounters_moved', v_encounters_count,
    'vitals_moved', v_vitals_count,
    'transfusions_moved', v_transfusions_count,
    'actions_moved', v_actions_count,
    'surgeries_moved', v_surgeries_count,
    'therapy_episodes_moved', v_therapy_count,
    'merged_at', now(),
    'merged_by', v_user_name
  );
end;
$$;

grant execute on function public.merge_mci_patient(uuid, uuid, text) to authenticated;

notify pgrst, 'reload schema';
