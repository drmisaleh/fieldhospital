-- A merge can be undone by an administrator, from a ledger the merge
-- writes before it moves anything.
--
-- merge_patients now records, in patient_merges and patient_merge_moves,
-- every row it is about to repoint (table, column, primary key) and the
-- survivor's fields it fills in (blood group, allergy text, phone numbers),
-- before and after. unmerge_patients puts back exactly those rows that
-- still point at the survivor, reopens the record that went, moves its
-- identifiers (its MRN, its alias, a previous name) back to it, restores
-- the survivor's filled-in fields that nobody has changed since, and looks
-- for possible matches again.
--
-- What it cannot put back, it says rather than guesses: anything recorded
-- on the survivor after the merge stays there, and a row moved on again by
-- a later merge is counted as not moved. If the survivor has itself been
-- merged since, that merge is undone first.
--
-- Undoing a merge is the administrator's (is_admin), with a reason, and is
-- audited. The tables name the two records source_patient_id and
-- target_patient_id, not patient_id, so no later merge repoints them.

create table if not exists public.patient_merges (
  id                 uuid primary key default gen_random_uuid(),
  source_patient_id  uuid not null references public.patients (id),
  target_patient_id  uuid not null references public.patients (id),
  reason             text not null,
  merged_by          uuid references auth.users (id),
  merged_at          timestamptz not null default now(),
  target_before      jsonb not null default '{}',
  target_after       jsonb,
  status             text not null default 'done' check (status in ('done', 'undone')),
  undone_by          uuid references auth.users (id),
  undone_at          timestamptz,
  undo_reason        text
);

create table if not exists public.patient_merge_moves (
  id           bigint generated always as identity primary key,
  merge_id     uuid not null references public.patient_merges (id),
  table_name   text not null,
  column_name  text not null,
  pk_column    text not null,
  row_key      text not null
);

create index if not exists patient_merges_source_idx on public.patient_merges (source_patient_id);
create index if not exists patient_merges_target_idx on public.patient_merges (target_patient_id);
create index if not exists patient_merges_merged_by_idx on public.patient_merges (merged_by);
create index if not exists patient_merges_undone_by_idx on public.patient_merges (undone_by);
create index if not exists patient_merge_moves_merge_idx on public.patient_merge_moves (merge_id);

alter table public.patient_merges enable row level security;
alter table public.patient_merge_moves enable row level security;

-- A merge is read with either of its records.
drop policy if exists patient_merges_select on public.patient_merges;
create policy patient_merges_select on public.patient_merges
  for select to authenticated
  using (exists (select 1 from public.patients p where p.id in (source_patient_id, target_patient_id)));

-- The ledger itself is the database's.
revoke all on public.patient_merges, public.patient_merge_moves from anon;
revoke insert, update, delete on public.patient_merges from authenticated;
revoke all on public.patient_merge_moves from authenticated;
grant select on public.patient_merges to authenticated;

-- ---------------------------------------------------------------------------
-- merge_patients writes the ledger. Otherwise unchanged from 20261226300000.
-- ---------------------------------------------------------------------------

create or replace function public.merge_patients(
  p_source_id uuid,
  p_target_id uuid,
  p_reason    text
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
  v_reason              text := nullif(trim(coalesce(p_reason, '')), '');
  v_merge_id            uuid;
  v_pk                  text;
  v_therapy_count       int := 0;
  v_col                 record;
  v_left_behind         boolean;
begin
  -- Merging moves a whole chart and cannot be undone from the app. It was
  -- open to anyone with create_encounter; it is now merge_patient's alone.
  if not public.has_permission('merge_patient') then
    raise exception 'Permission denied: merging records requires the merge_patient permission'
      using errcode = '42501';
  end if;

  if v_reason is null then
    raise exception 'Say why these records are the same person' using errcode = '22023';
  end if;

  if p_source_id = p_target_id then
    raise exception 'Source patient and target patient must be distinct' using errcode = '22023';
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

  -- An identified record merged into an unknown one would leave the known
  -- name on a tombstone and the chart under an alias. The unknown record is
  -- the one that goes.
  if not v_source.is_unidentified and v_target.is_unidentified then
    raise exception
      'Merge the unidentified record into the identified one, not the other way round'
      using errcode = '22023';
  end if;

  -- An identity awaiting a check on the record that goes would follow it to
  -- the survivor and claim to name them. Withdraw it: the merge is the answer.
  update public.patient_identity_proposals
     set status = 'withdrawn',
         decided_by = auth.uid(),
         decided_by_name = public.identity_actor_name(),
         decided_at = now(),
         decision_note = 'Record merged into ' || v_target.mrn
   where patient_id = p_source_id and status = 'pending';

  -- The ledger: every row this merge is about to move, by table, column and
  -- primary key, and the survivor's fields it is about to fill in. Written
  -- before anything moves, so an undo puts back exactly these rows. A table
  -- without a one-column primary key cannot be put back, and stops the
  -- merge rather than make it irreversible.
  insert into public.patient_merges (source_patient_id, target_patient_id, reason, merged_by, target_before)
  values (p_source_id, p_target_id, v_reason, auth.uid(),
          jsonb_build_object('blood_group', v_target.blood_group, 'allergies', v_target.allergies,
                             'phone_numbers', to_jsonb(v_target.phone_numbers)))
  returning id into v_merge_id;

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
    select string_agg(a.attname, ',') into v_pk
      from pg_index ix
      join pg_attribute a on a.attrelid = ix.indrelid and a.attnum = any (ix.indkey)
     where ix.indrelid = format('public.%I', v_col.table_name)::regclass and ix.indisprimary;
    if v_pk is null or v_pk like '%,%' then
      raise exception 'Merge refused: %.% has no one-column primary key, so the merge could not be undone',
        v_col.table_name, v_col.column_name using errcode = '55000';
    end if;
    execute format(
      'insert into public.patient_merge_moves (merge_id, table_name, column_name, pk_column, row_key)
       select $1, %L, %L, %L, %I::text from public.%I where %I = $2',
      v_col.table_name, v_col.column_name, v_pk, v_pk, v_col.table_name, v_col.column_name
    ) using v_merge_id, p_source_id;
  end loop;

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

  -- 9. Who the record that goes was stays findable. Its MRN is on tubes,
  -- blood units and its band: it now finds the survivor. A known record's
  -- name is kept as a previous name. Its aliases came across with the
  -- patient_id sweep above; on a known survivor they are no longer a name.
  insert into public.patient_identifiers (patient_id, issued_to_patient_id, kind, value, issued_by, retired_at)
  values (p_target_id, p_source_id, 'retired_mrn', v_source.mrn, auth.uid(), now());

  if not v_source.is_unidentified and lower(trim(v_source.name)) <> lower(trim(v_target.name)) then
    insert into public.patient_identifiers (patient_id, issued_to_patient_id, kind, value, issued_by, retired_at)
    values (p_target_id, p_source_id, 'previous_name', trim(v_source.name), auth.uid(), now());
  end if;

  if not v_target.is_unidentified then
    update public.patient_identifiers
       set retired_at = now()
     where patient_id = p_target_id and kind = 'alias' and retired_at is null;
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
         merge_notes = v_reason,
         updated_at = now()
   where id = p_source_id;

  -- What the survivor's filled-in fields became, so an undo restores only
  -- those nobody has changed since.
  update public.patient_merges m
     set target_after = jsonb_build_object('blood_group', p.blood_group, 'allergies', p.allergies,
                                           'phone_numbers', to_jsonb(p.phone_numbers))
    from public.patients p
   where m.id = v_merge_id and p.id = p_target_id;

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
      v_reason,
      jsonb_build_object(
        'source_id', p_source_id,
        'source_name', v_source.name,
        'source_mrn', v_source.mrn,
        'target_id', p_target_id,
        'target_name', v_target.name,
        'target_mrn', v_target.mrn,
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
    'source_mrn', v_source.mrn,
    'target_mrn', v_target.mrn,
    'merge_id', v_merge_id,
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

revoke execute on function public.merge_patients(uuid, uuid, text) from public, anon;
grant execute on function public.merge_patients(uuid, uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- unmerge_patients
-- ---------------------------------------------------------------------------

create or replace function public.unmerge_patients(p_merge_id uuid, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_m       record;
  v_source  record;
  v_target  record;
  v_mv      record;
  v_n       int;
  v_moved   int := 0;
  v_missed  int := 0;
begin
  if not public.is_admin() then
    raise exception 'Permission denied: undoing a merge is an administrator''s' using errcode = '42501';
  end if;
  if nullif(trim(coalesce(p_reason, '')), '') is null then
    raise exception 'Say why the merge is undone' using errcode = '22023';
  end if;

  select * into v_m from public.patient_merges where id = p_merge_id for update;
  if not found then
    raise exception 'Merge % not found', p_merge_id using errcode = 'P0002';
  end if;
  if v_m.status <> 'done' then
    raise exception 'This merge was already undone' using errcode = '55000';
  end if;

  select * into v_source from public.patients where id = v_m.source_patient_id for update;
  select * into v_target from public.patients where id = v_m.target_patient_id for update;
  if not v_source.is_merged or v_source.merged_into_id is distinct from v_target.id then
    raise exception 'The record that went is no longer merged into this one' using errcode = '55000';
  end if;
  if v_target.is_merged then
    raise exception 'The surviving record has itself been merged since; undo that merge first'
      using errcode = '55000';
  end if;

  for v_mv in select * from public.patient_merge_moves where merge_id = p_merge_id order by id loop
    execute format('update public.%I set %I = $1 where %I::text = $2 and %I = $3',
                   v_mv.table_name, v_mv.column_name, v_mv.pk_column, v_mv.column_name)
      using v_source.id, v_mv.row_key, v_target.id;
    get diagnostics v_n = row_count;
    if v_n > 0 then v_moved := v_moved + v_n; else v_missed := v_missed + 1; end if;
  end loop;

  -- Its own identifiers go back with it: the MRN and name the merge kept on
  -- the survivor, and its alias, findable again while it is unknown.
  update public.patient_identifiers
     set patient_id = v_source.id
   where issued_to_patient_id = v_source.id and patient_id = v_target.id;
  update public.patient_identifiers
     set retired_at = null
   where patient_id = v_source.id and kind = 'alias' and v_source.is_unidentified
     and retired_at >= v_m.merged_at;

  update public.patients
     set is_merged = false, merged_into_id = null, merged_at = null, merged_by_id = null, merge_notes = null
   where id = v_source.id;

  -- The survivor's filled-in fields, where nobody has changed them since.
  update public.patients p
     set blood_group = case when p.blood_group is not distinct from (v_m.target_after->>'blood_group')
                            then v_m.target_before->>'blood_group' else p.blood_group end,
         allergies = case when p.allergies is not distinct from (v_m.target_after->>'allergies')
                          then v_m.target_before->>'allergies' else p.allergies end,
         phone_numbers = case when to_jsonb(p.phone_numbers) = v_m.target_after->'phone_numbers'
                              then array(select jsonb_array_elements_text(v_m.target_before->'phone_numbers'))
                              else p.phone_numbers end
   where p.id = v_target.id and v_m.target_after is not null;

  update public.patient_merges
     set status = 'undone', undone_by = auth.uid(), undone_at = now(), undo_reason = trim(p_reason)
   where id = p_merge_id;

  perform public.refresh_identity_candidates(v_source.id);
  perform public.identity_audit(v_source.id, 'patient_unmerged', trim(p_reason),
    jsonb_build_object('merge_id', p_merge_id, 'target_id', v_target.id, 'target_mrn', v_target.mrn,
                       'rows_moved_back', v_moved, 'rows_not_moved', v_missed));

  return jsonb_build_object('source_patient_id', v_source.id, 'target_patient_id', v_target.id,
                            'rows_moved_back', v_moved, 'rows_not_moved', v_missed);
end;
$$;

revoke execute on function public.unmerge_patients(uuid, text) from public, anon;
grant execute on function public.unmerge_patients(uuid, text) to authenticated;

comment on function public.unmerge_patients(uuid, text) is
  'Undoes a merge from its ledger: the rows it moved that still point at the '
  'survivor go back, the record that went reopens. Administrators only.';

notify pgrst, 'reload schema';
