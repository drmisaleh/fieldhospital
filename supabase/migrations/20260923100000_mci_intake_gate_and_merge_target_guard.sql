-- Migration: 20260923100000_mci_intake_gate_and_merge_target_guard.sql
-- Description: Two ways the MCI path let something through that every other
-- path in this schema refuses.
--
-- 1. mci_rapid_intake asked nobody's permission.
--
--    It is security definer and owned by the table owner, so the policies on
--    the tables it writes are not evaluated for its inserts. Those policies
--    are the only thing gating patient and encounter creation:
--
--      patients_insert    with check (has_permission('create_encounter'))
--      encounters_insert  with check (has_permission('create_encounter'))
--                         -- both 20260904120000
--
--    Every sibling RPC in this feature checks something -- declare_mci_incident,
--    add_mci_event, enroll_encounter_in_mci and merge_mci_patient all do. This
--    one checked nothing at all, so any authenticated user could create patient
--    and encounter rows through it without holding create_encounter.
--
--    It now requires create_encounter, which is parity with the two policies it
--    bypasses rather than a new rule. No seeded role loses anything: every role
--    that holds triage_patient holds create_encounter too (admin, doctor and
--    nurse, from 20260904000000). A custom role built to run intake and given
--    only triage_patient would now be refused, and should be granted
--    create_encounter -- the error names the permission so that is a one-line
--    fix on the roles screen rather than a puzzle during an incident.
--
--    guard_encounter_transitions still enforces triage_patient on the triage
--    level itself. The two checks are different questions and both apply.
--
-- 2. A chart could be merged onto a record that was itself already merged.
--
--    merge_mci_patient refused a source that had been merged, but never asked
--    the same of the target. So with A already merged into B, merging C into A
--    was allowed: every encounter, vital, order, transfusion and surgical
--    record belonging to C moved onto A, and C was tombstoned. A is itself a
--    tombstone the directory filters out, so C's whole clinical record became
--    unreachable from either chart -- and the merge is irreversible.
--
--    The target is now checked the same way the source is. It raises and names
--    the surviving record rather than following merged_into_id to it: this
--    operation cannot be undone, and silently redirecting it to a patient the
--    operator did not choose is not a kindness. Re-running deliberately against
--    the named record is.
--
--    This also closes the two-record cycle. B merged into A is refused once A
--    is merged into B, because the target check sees it.
--
-- Unchanged, and still open: the merge remains callable with create_encounter
-- as an alternative to merge_patient, which is a wide gate for an irreversible
-- operation. Narrowing it is a policy decision about who may merge, not a bug
-- fix, and is left alone here.
--
-- The rest of both bodies is restated verbatim from 20260923000000 and
-- 20260922500000. plpgsql has no way to extend a function, as the four
-- previous fixes to the merge already noted.
--
-- DATABASE IMPACT
--   fn mci_rapid_intake    create or replace: 1 permission check added
--   fn merge_mci_patient   create or replace: 1 target guard added
--   fn merge_patients      unchanged wrapper, restated alongside it
--   schema                 no change
--   RLS                    no change; both still security definer
--   data migration         none
--   breaking               a role holding triage_patient but not
--                          create_encounter can no longer run rapid intake

-- ---------------------------------------------------------------------------
-- mci_rapid_intake: gated on create_encounter.
-- ---------------------------------------------------------------------------

create or replace function public.mci_rapid_intake(
  p_incident_id uuid default null,
  p_tag text default null,
  p_gender text default 'other',
  p_age_years int default 30,
  p_unidentified_label text default null,
  p_triage_level text default 'immediate',
  p_chief_complaint text default null,
  p_systolic int default null,
  p_diastolic int default null,
  p_heart_rate int default null,
  p_respiratory_rate int default null,
  p_spo2 int default null,
  p_conscious_level text default null,
  p_injuries jsonb default null,
  p_event_id uuid default null
) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_incident_id uuid;
  v_event_id    uuid;
  v_tag         text;
  v_tag_prefix  text;
  v_seq         int;
  v_attempts    int := 0;
  v_patient_id  uuid;
  v_encounter_id uuid;
  v_dob         date;
  v_gender      public.gender;
  v_triage      public.er_triage_level;
  v_user_name   text;
  v_user_id     text;
  v_bp          text;
begin
  -- This function writes public.patients and public.encounters as its owner,
  -- so neither table's insert policy is consulted. Both require
  -- create_encounter, and so does this.
  if not public.has_permission('create_encounter') then
    raise exception
      'Permission denied: registering a casualty requires the create_encounter permission'
      using errcode = '42501';
  end if;

  -- Resolve caller user ID and display name
  v_user_id := auth.uid()::text;
  select coalesce(p.name, u.raw_user_meta_data->>'full_name', u.email, 'Staff')
    into v_user_name
    from auth.users u
    left join public.profiles p on p.id = u.id
   where u.id = auth.uid();

  v_user_name := coalesce(v_user_name, 'Staff');

  -- Resolve MCI: explicit id, else the live MCI
  v_incident_id := p_incident_id;
  if v_incident_id is null then
    select id, tag_prefix into v_incident_id, v_tag_prefix
      from public.mci_incidents
     where stood_down_at is null
     order by declared_at desc
     limit 1;
  else
    select tag_prefix into v_tag_prefix
      from public.mci_incidents
     where id = v_incident_id;
  end if;

  -- Resolve event: explicit id must belong to the resolved MCI; otherwise
  -- default to the MCI's most recently declared event.
  v_event_id := null;
  if v_incident_id is not null then
    if p_event_id is not null then
      select e.id into v_event_id
        from public.mci_events e
       where e.id = p_event_id and e.mci_incident_id = v_incident_id;
      if v_event_id is null then
        raise exception 'Event % does not belong to MCI %', p_event_id, v_incident_id;
      end if;
    else
      select e.id into v_event_id
        from public.mci_events e
       where e.mci_incident_id = v_incident_id
       order by e.declared_at desc
       limit 1;
    end if;
  end if;

  -- Tag allocation.
  if p_tag is not null and trim(p_tag) <> '' then
    -- A tag off a paper triage card. Say which tag clashed; a raw duplicate-key
    -- error tells the person holding the card nothing they can act on.
    v_tag := upper(trim(p_tag));
    if v_incident_id is not null and exists (
      select 1
        from public.encounters
       where mci_incident_id = v_incident_id
         and upper(trim(casualty_tag)) = v_tag
    ) then
      raise exception
        'Casualty tag % is already in use in this MCI', v_tag
        using errcode = '23505';
    end if;
  elsif v_incident_id is not null then
    -- Bump until the tag is free. Without the exit condition a collision with a
    -- hand-typed tag rolled the increment back and regenerated the same tag
    -- forever; the loop is what lets the counter move past an occupied number.
    loop
      update public.mci_incidents
         set casualty_seq = casualty_seq + 1
       where id = v_incident_id
       returning casualty_seq into v_seq;

      v_tag := coalesce(v_tag_prefix, 'MCI-') || lpad(v_seq::text, 3, '0');

      exit when not exists (
        select 1
          from public.encounters
         where mci_incident_id = v_incident_id
           and upper(trim(casualty_tag)) = upper(trim(v_tag))
      );

      v_attempts := v_attempts + 1;
      if v_attempts >= 50 then
        raise exception
          'Could not allocate a free casualty tag for MCI % after % attempts',
          v_incident_id, v_attempts
          using errcode = '55000';
      end if;
    end loop;
  else
    -- No incident: encounters_mci_tag_uniq is partial on mci_incident_id, so
    -- nothing is enforced here and there is no collision to search for.
    v_tag := 'MCI-' || to_char(now(), 'DDMON') || '-' || lpad(floor(random() * 900 + 100)::text, 3, '0');
  end if;

  -- Estimate DOB from age (default Jan 1st of estimated year)
  v_dob := (date_trunc('year', now()) - (coalesce(p_age_years, 30) || ' years')::interval)::date;

  -- Map gender. Unrecognised input raises rather than quietly becoming 'other'.
  if nullif(trim(coalesce(p_gender, '')), '') is null then
    v_gender := 'other'::public.gender;
  else
    v_gender := public.gender_from_text(p_gender);
    if v_gender is null then
      raise exception 'Unknown gender %; expected one of %',
        p_gender, enum_range(null::public.gender)
        using errcode = '22P02';
    end if;
  end if;

  -- Map triage level. Unrecognised input raises: defaulting is what filed every
  -- GREEN casualty as RED. An absent level means untriaged, which the board
  -- already ranks first for review.
  if nullif(trim(coalesce(p_triage_level, '')), '') is null then
    v_triage := null;
  else
    v_triage := public.er_triage_level_from_text(p_triage_level);
    if v_triage is null then
      raise exception 'Unknown triage level %; expected one of %',
        p_triage_level, enum_range(null::public.er_triage_level)
        using errcode = '22P02';
    end if;
  end if;

  -- 1. Create Patient (flagged created_via_rapid_intake to hide from routine patient directory)
  insert into public.patients (
    name,
    date_of_birth,
    national_id,
    gender,
    phone_numbers,
    is_unidentified,
    dob_is_estimated,
    unidentified_label,
    created_via_rapid_intake,
    mci_incident_id,
    created_at,
    updated_at
  ) values (
    'Unidentified ' || v_tag,
    v_dob,
    null,
    v_gender,
    '{}',
    true,
    true,
    nullif(trim(p_unidentified_label), ''),
    true,
    v_incident_id,
    now(),
    now()
  ) returning id into v_patient_id;

  -- 2. Create ER Encounter (created_by is set to the authenticated user UUID)
  insert into public.encounters (
    patient_id,
    type,
    "timestamp",
    triage_level,
    mci_incident_id,
    mci_event_id,
    casualty_tag,
    referral_source,
    anatomical_injuries,
    created_by
  ) values (
    v_patient_id,
    'er'::public.service_type,
    now(),
    v_triage,
    v_incident_id,
    v_event_id,
    v_tag,
    nullif(trim(coalesce(p_chief_complaint, '')), ''),
    case
      when p_injuries is null then null
      when jsonb_typeof(p_injuries) = 'array' then p_injuries
      else null
    end,
    coalesce(v_user_id, v_user_name, 'Staff')
  ) returning id into v_encounter_id;

  -- 3. Create Vitals entry if any vital sign provided
  if p_systolic is not null and p_diastolic is not null then
    v_bp := p_systolic::text || '/' || p_diastolic::text;
  elsif p_systolic is not null then
    v_bp := p_systolic::text;
  else
    v_bp := null;
  end if;

  if v_bp is not null or p_heart_rate is not null or p_respiratory_rate is not null or p_spo2 is not null or p_conscious_level is not null then
    insert into public.vitals (
      patient_id,
      encounter_id,
      "timestamp",
      blood_pressure,
      heart_rate,
      respiratory_rate,
      spo2,
      conscious_level,
      created_by
    ) values (
      v_patient_id,
      v_encounter_id,
      now(),
      v_bp,
      p_heart_rate,
      p_respiratory_rate,
      p_spo2,
      nullif(trim(p_conscious_level), ''),
      coalesce(v_user_id, v_user_name, 'Staff')
    );
  end if;

  return jsonb_build_object(
    'patient_id', v_patient_id,
    'encounter_id', v_encounter_id,
    'casualty_tag', v_tag,
    'incident_id', v_incident_id,
    'event_id', v_event_id
  );
end $$;

grant execute on function public.mci_rapid_intake(
  uuid, text, text, int, text, text, text, int, int, int, int, int, text, jsonb, uuid
) to authenticated;

-- ---------------------------------------------------------------------------
-- merge_mci_patient: the target is checked the same way the source is.
-- ---------------------------------------------------------------------------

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
  -- to both charts. Fail loudly instead, and roll the whole thing back.
  if exists (select 1 from public.patients
              where id = p_source_id) then
    if to_regclass('public.mhpss_episodes') is not null
       and exists (select 1 from public.mhpss_episodes where patient_id = p_source_id) then
      raise exception 'Merge incomplete: MHPSS episodes still reference the '
        'source patient %.', p_source_id using errcode = 'P0001';
    end if;
    if to_regclass('public.physio_episodes') is not null
       and exists (select 1 from public.physio_episodes where patient_id = p_source_id) then
      raise exception 'Merge incomplete: physiotherapy episodes still '
        'reference the source patient %.', p_source_id using errcode = 'P0001';
    end if;
  end if;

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

-- Keep merge_patients aligned
create or replace function public.merge_patients(
  p_source_id uuid,
  p_target_id uuid,
  p_reason    text default 'Duplicate casualty registered during MCI'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
begin
  return public.merge_mci_patient(p_source_id, p_target_id, p_reason);
end;
$$;

grant execute on function public.merge_patients(uuid, uuid, text) to authenticated;

-- Notify PostgREST to reload schema cache
notify pgrst, 'reload schema';
