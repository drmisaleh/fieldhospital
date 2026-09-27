-- =============================================================================
-- A patient's allergies become rows, and the free text becomes their summary
-- =============================================================================
-- Phase 2 of the structured allergy record (docs/allergy-design.md).
--
-- patient_allergies holds one row per allergy or intolerance, shaped after
-- FHIR AllergyIntolerance: what (a catalog code from 20260927200000, or the
-- words as given when there is no code), what happened (reactions,
-- severity, criticality), how sure we are (verification_status), whether
-- it still applies (clinical_status), and who said so. Nothing is deleted:
-- an entry is refuted, inactivated, resolved or marked entered in error,
-- each with a reason, and every change is kept on the row's history.
--
-- patients.allergy_status says what the list means when it is empty:
-- 'unknown' (nobody has asked) is not 'nkda' (asked, none). 'hasAllergies'
-- is derived from the rows and cannot be set by hand; NKDA is refused while
-- a drug allergy is on the record. Taking the last one off falls back to
-- unknown, not to NKDA, so somebody has to ask again.
--
-- patients.allergies stays, as a summary this migration's triggers keep in
-- step with the rows: "Penicillins (anaphylaxis); Latex (rash) [unverified]",
-- or "NKDA", or null. Everything that already reads it - the merge, printed
-- documents, @ALLERGIES@, the transitional AllergyCheck - keeps working. A
-- client that still writes the text (an older build, a registration form
-- not yet moved to the structured capture) has it imported as unverified
-- rows. Text written by a server function (the merge's step 10) is ignored:
-- the rows moved with the merge, and the summary is rebuilt from them.
--
-- The existing free text is imported now, as rows marked unverified with
-- source legacyImport and the text they came from, for a clinician to
-- reconcile. Entries the catalog recognises are coded; the rest keep their
-- words. "NKDA" alone sets the status to nkda, unreviewed.
--
-- merge_mci_patient needs no change: its sweep (step 8c) moves every
-- patient_id column, and the guard below folds an allergy the target
-- already has into the target's row rather than tripping the one-active-
-- entry index.
--
-- DATABASE IMPACT: five columns on patients; one new table; a backfill that
-- parses each non-empty patients.allergies once. Writes to patients.allergies
-- now run one small trigger.

-- ---------------------------------------------------------------------------
-- 1. The status on the patient
-- ---------------------------------------------------------------------------
alter table public.patients
  add column if not exists allergy_status text not null default 'unknown',
  add column if not exists allergy_high_risk boolean not null default false,
  add column if not exists allergy_reviewed_at timestamptz,
  add column if not exists allergy_reviewed_by_id uuid,
  add column if not exists allergy_reviewed_by_name text;

alter table public.patients drop constraint if exists patients_allergy_status_check;
alter table public.patients add constraint patients_allergy_status_check
  check (allergy_status in ('unknown', 'nkda', 'hasAllergies'));

comment on column public.patients.allergy_status is
  'unknown: nobody has asked. nkda: asked, no known drug allergies. hasAllergies: derived from patient_allergies.';
comment on column public.patients.allergy_high_risk is
  'An active allergy with high criticality, severe severity or a severe reaction. Kept by the summary trigger.';
comment on column public.patients.allergies is
  'Summary of patient_allergies, kept by trigger. Text written here by a client is imported as unverified rows.';

-- ---------------------------------------------------------------------------
-- 2. The rows
-- ---------------------------------------------------------------------------
create table if not exists public.patient_allergies (
  id                   uuid primary key default gen_random_uuid(),
  patient_id           uuid not null references public.patients (id),
  encounter_id         uuid references public.encounters (id),
  allergen_code        text references public.allergens (code),
  substance            text not null check (length(trim(substance)) > 0),
  category             text not null default 'other'
                         check (category in ('drug', 'food', 'environment', 'material', 'other')),
  type                 text not null default 'allergy'
                         check (type in ('allergy', 'intolerance')),
  criticality          text not null default 'unableToAssess'
                         check (criticality in ('low', 'high', 'unableToAssess')),
  severity             text check (severity in ('mild', 'moderate', 'severe')),
  reactions            text[] not null default '{}'
                         check (reactions <@ array[
                           'anaphylaxis', 'angioedema', 'bronchospasm', 'hypotension',
                           'urticaria', 'rash', 'pruritus', 'sjsTen', 'dress', 'giUpset',
                           'other']::text[]),
  reaction_note        text,
  onset_date           date,
  onset_note           text,
  last_occurrence      date,
  source               text not null default 'patient'
                         check (source in ('patient', 'relative', 'clinician', 'record', 'legacyImport')),
  verification_status  text not null default 'unverified'
                         check (verification_status in ('unverified', 'confirmed', 'refuted', 'enteredInError')),
  clinical_status      text not null default 'active'
                         check (clinical_status in ('active', 'inactive', 'resolved')),
  status_reason        text,
  note                 text,
  legacy_text          text,
  recorded_at          timestamptz not null default now(),
  recorded_by_id       uuid default auth.uid(),
  recorded_by_name     text,
  verified_at          timestamptz,
  verified_by_id       uuid,
  verified_by_name     text,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),
  history              jsonb not null default '[]'::jsonb
);

comment on table public.patient_allergies is
  'One allergy or intolerance on a patient''s record (FHIR AllergyIntolerance). Never deleted: refuted, inactivated, resolved or entered in error, with a reason.';
comment on column public.patient_allergies.allergen_code is
  'The catalog code, when there is one. Null for an allergy recorded in the words given.';
comment on column public.patient_allergies.legacy_text is
  'The free-text entry this row was imported from, kept for reconciliation.';
comment on column public.patient_allergies.history is
  'Every change to the row: who, when, and what it was before.';

create index if not exists patient_allergies_patient_idx on public.patient_allergies (patient_id);

-- One live entry per allergen, and per uncoded substance. Refuted and
-- entered-in-error rows, and inactive ones, do not count.
create unique index if not exists patient_allergies_one_active_code
  on public.patient_allergies (patient_id, allergen_code)
  where allergen_code is not null
    and clinical_status = 'active'
    and verification_status not in ('refuted', 'enteredInError');
create unique index if not exists patient_allergies_one_active_text
  on public.patient_allergies (patient_id, lower(trim(substance)))
  where allergen_code is null
    and clinical_status = 'active'
    and verification_status not in ('refuted', 'enteredInError');

drop trigger if exists patient_allergies_touch_updated_at on public.patient_allergies;
create trigger patient_allergies_touch_updated_at
  before update on public.patient_allergies
  for each row execute function public.touch_updated_at();

-- ---------------------------------------------------------------------------
-- 3. Reading free text
--
-- lib/data/services/legacy_allergy_parser.dart is the same parser in Dart,
-- for the mock; test/legacy_allergy_parser_parity_test.dart holds the word
-- lists together.
-- ---------------------------------------------------------------------------

-- Every catalog code [p_text] names, as whole words (plurals allowed); a
-- code whose class is also named is dropped. AllergyCatalog.resolveCodes.
create or replace function public.resolve_allergen_codes(p_text text)
returns text[]
language plpgsql stable set search_path = public as $$
declare
  v_text  text := lower(coalesce(p_text, ''));
  v_found text[] := '{}';
  v_out   text[] := '{}';
  a       record;
  t       text;
  c       text;
begin
  if trim(v_text) = '' then
    return v_out;
  end if;
  for a in select code, name, synonyms from public.allergens where is_active loop
    foreach t in array (array[lower(a.name), replace(a.code, '_', ' ')] || a.synonyms) loop
      t := trim(t);
      continue when length(t) < 3;
      if v_text ~ ('(^|[^a-z0-9])'
                   || regexp_replace(t, '([.^$*+?()\[\]{}|\\-])', '\\\1', 'g')
                   || '(s|es)?([^a-z0-9]|$)') then
        v_found := v_found || a.code;
        exit;
      end if;
    end loop;
  end loop;
  foreach c in array v_found loop
    if not exists (
      with recursive up(code, depth) as (
        select parent_code, 1 from public.allergens where code = c
        union all
        select al.parent_code, up.depth + 1 from public.allergens al join up on al.code = up.code
         where up.code is not null and up.depth < 50
      )
      select 1 from up where code = any (v_found)
    ) then
      v_out := v_out || c;
    end if;
  end loop;
  return v_out;
end;
$$;

-- The reaction codes [p_text] describes, from the start of a word.
create or replace function public.allergy_reaction_codes(p_text text)
returns text[]
language sql immutable as $$
  select coalesce(array_agg(distinct k.code order by k.code), '{}')
    from (values
      ('anaphyla', 'anaphylaxis'),
      ('angioedema', 'angioedema'),
      ('swelling', 'angioedema'),
      ('swollen', 'angioedema'),
      ('bronchospasm', 'bronchospasm'),
      ('wheez', 'bronchospasm'),
      ('hypotension', 'hypotension'),
      ('collapse', 'hypotension'),
      ('urticaria', 'urticaria'),
      ('hives', 'urticaria'),
      ('rash', 'rash'),
      ('itch', 'pruritus'),
      ('prurit', 'pruritus'),
      ('stevens', 'sjsTen'),
      ('sjs', 'sjsTen'),
      ('epidermal necrolysis', 'sjsTen'),
      ('dress', 'dress'),
      ('nausea', 'giUpset'),
      ('vomit', 'giUpset'),
      ('diarrh', 'giUpset'),
      ('gi upset', 'giUpset'),
      ('stomach', 'giUpset')
    ) as k(word, code)
   where lower(coalesce(p_text, '')) ~ ('(^|[^a-z])' || k.word);
$$;

-- An entry that says there is nothing: NKDA, no known allergies, none.
create or replace function public.allergy_text_is_negative(p_entry text)
returns boolean
language sql immutable as $$
  select lower(trim(coalesce(p_entry, ''))) ~ '(^|[^a-z])(nkda|nka)([^a-z]|$)'
      or lower(coalesce(p_entry, '')) like '%no known%'
      or lower(coalesce(p_entry, '')) like '%nil known%'
      or lower(coalesce(p_entry, '')) like '%no allergies%'
      or lower(trim(coalesce(p_entry, ''))) in ('none', 'nil', 'no');
$$;

-- A comparable form of an entry: lower case, bracketed asides removed.
create or replace function public.allergy_text_base(p_text text)
returns text
language sql immutable as $$
  select lower(trim(regexp_replace(
           regexp_replace(coalesce(p_text, ''), '\s*[\(\[][^\)\]]*[\)\]]', '', 'g'),
           '\s+', ' ', 'g')));
$$;

-- One row per allergy [p_text] names. The entries are split on , ; and
-- newlines, except commas inside brackets, so the summary reads back.
create or replace function public.parse_allergy_text(p_text text)
returns table (
  substance     text,
  allergen_code text,
  category      text,
  type          text,
  criticality   text,
  reactions     text[],
  reaction_note text,
  legacy_text   text,
  is_negative   boolean
)
language plpgsql stable set search_path = public as $$
declare
  v_entry    text;
  v_clean    text;
  v_note     text;
  v_react    text[];
  v_codes    text[];
  v_type     text;
  v_crit     text;
  v_paren    text;
  v_code     text;
  v_kind     text;
begin
  for v_entry in
    select trim(e) from regexp_split_to_table(coalesce(p_text, ''), '[;\n]|,(?![^()]*\))') e
  loop
    continue when v_entry = '';
    if public.allergy_text_is_negative(v_entry) then
      substance := v_entry; allergen_code := null; category := null; type := null;
      criticality := null; reactions := '{}'; reaction_note := null;
      legacy_text := v_entry; is_negative := true;
      return next;
      continue;
    end if;

    v_react := public.allergy_reaction_codes(v_entry);
    v_note := null;
    -- Square-bracketed asides are the summary's own ([unverified]).
    v_clean := trim(regexp_replace(v_entry, '\s*\[[^\]]*\]', '', 'g'));
    -- "Penicillin - anaphylaxis", "Codeine: vomiting"
    if v_clean ~ '\s[-–]\s|:' then
      v_note := trim(substring(v_clean from '(?:\s[-–]\s|:)(.*)$'));
      v_clean := trim(regexp_replace(v_clean, '(\s[-–]\s|:).*$', ''));
    end if;
    -- "(rash)", "(anaphylaxis, urticaria)": a bracket that is a reaction
    for v_paren in select m[1] from regexp_matches(v_clean, '\(([^)]*)\)', 'g') m loop
      if cardinality(public.allergy_reaction_codes(v_paren)) > 0
         or lower(v_paren) ~ 'intoleran|reaction|unverified' then
        v_note := nullif(trim(concat_ws('; ', v_note, v_paren)), '');
        v_clean := trim(replace(v_clean, '(' || v_paren || ')', ''));
      end if;
    end loop;
    v_clean := trim(regexp_replace(v_clean, '^(allergic to|allergy to|allergies to)\s+', '', 'i'));
    v_clean := trim(regexp_replace(v_clean, '\s+(allergy|allergies)$', '', 'i'));
    v_clean := trim(both ' .-' from v_clean);
    if v_clean = '' then
      v_clean := v_entry;
    end if;

    v_type := case
      when lower(v_entry) ~ 'intoleran' then 'intolerance'
      when cardinality(v_react) > 0 and v_react <@ array['giUpset'] then 'intolerance'
      else 'allergy'
    end;
    v_crit := case
      when v_react && array['anaphylaxis', 'angioedema', 'bronchospasm', 'hypotension', 'sjsTen', 'dress']
        then 'high'
      else 'unableToAssess'
    end;

    v_codes := public.resolve_allergen_codes(v_clean);
    if cardinality(v_codes) = 0 then
      substance := v_clean; allergen_code := null; category := 'other';
      type := v_type; criticality := v_crit; reactions := v_react;
      reaction_note := v_note; legacy_text := v_entry; is_negative := false;
      return next;
    else
      foreach v_code in array v_codes loop
        select a.name, a.kind into substance, v_kind from public.allergens a where a.code = v_code;
        allergen_code := v_code;
        category := case v_kind
          when 'food' then 'food'
          when 'material' then 'material'
          when 'environmental' then 'environment'
          when 'other' then 'other'
          else 'drug'
        end;
        type := v_type; criticality := v_crit; reactions := v_react;
        reaction_note := v_note; legacy_text := v_entry; is_negative := false;
        return next;
      end loop;
    end if;
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. The summary on the patient
-- ---------------------------------------------------------------------------
create or replace function public.refresh_patient_allergy_summary(p_patient_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_current text;
  v_status  text;
  v_has     boolean;
  v_high    boolean;
  v_list    text;
  v_text    text;
begin
  select allergy_status into v_current from public.patients where id = p_patient_id;
  if not found then
    return;
  end if;

  select
    bool_or(pa.category in ('drug', 'other')),
    bool_or(pa.type = 'allergy' and (
      pa.criticality = 'high' or pa.severity = 'severe'
      or pa.reactions && array['anaphylaxis', 'angioedema', 'bronchospasm', 'hypotension', 'sjsTen', 'dress'])),
    string_agg(
      pa.substance
        || case when cardinality(pa.reactions) > 0 then ' (' || (
             select string_agg(case r
                      when 'sjsTen' then 'SJS/TEN'
                      when 'dress' then 'DRESS'
                      when 'giUpset' then 'GI upset'
                      when 'other' then 'other reaction'
                      else r end, ', ')
               from unnest(pa.reactions) r) || ')' else '' end
        || case when pa.type = 'intolerance' then ' [intolerance]' else '' end
        || case when pa.verification_status = 'unverified' then ' [unverified]' else '' end,
      '; '
      order by (pa.criticality = 'high') desc, (pa.category = 'drug') desc, pa.substance)
    into v_has, v_high, v_list
    from public.patient_allergies pa
   where pa.patient_id = p_patient_id
     and pa.clinical_status = 'active'
     and pa.verification_status not in ('refuted', 'enteredInError');

  v_has := coalesce(v_has, false);
  v_high := coalesce(v_high, false);
  v_status := case
    when v_has then 'hasAllergies'
    when v_current = 'hasAllergies' then 'unknown'
    else v_current
  end;
  v_text := nullif(concat_ws('; ', case when v_status = 'nkda' then 'NKDA' end, v_list), '');

  perform set_config('app.allergy_summary', 'on', true);
  update public.patients
     set allergies = v_text,
         allergy_status = v_status,
         allergy_high_risk = v_high
   where id = p_patient_id
     and (allergies is distinct from v_text
          or allergy_status is distinct from v_status
          or allergy_high_risk is distinct from v_high);
  perform set_config('app.allergy_summary', 'off', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Importing free text
-- ---------------------------------------------------------------------------
create or replace function public.import_legacy_allergies(
  p_patient_id uuid,
  p_text text,
  p_source text default 'legacyImport'
) returns integer
language plpgsql security definer set search_path = public as $$
declare
  r          record;
  v_count    integer := 0;
  v_negative boolean := false;
begin
  for r in select * from public.parse_allergy_text(p_text) loop
    if r.is_negative then
      v_negative := true;
      continue;
    end if;
    -- Already on the record in any state - including refuted and entered
    -- in error, so stale text cannot bring those back. A coded entry is
    -- matched on its code alone: "Augmentin" is two rows from one text.
    continue when exists (
      select 1 from public.patient_allergies pa
       where pa.patient_id = p_patient_id
         and ((r.allergen_code is not null and pa.allergen_code = r.allergen_code)
           or (r.allergen_code is null
               and (public.allergy_text_base(pa.legacy_text) = public.allergy_text_base(r.legacy_text)
                 or (pa.allergen_code is null
                     and public.allergy_text_base(pa.substance) = public.allergy_text_base(r.substance)))))
    );
    insert into public.patient_allergies
      (patient_id, allergen_code, substance, category, type, criticality, reactions,
       reaction_note, source, verification_status, legacy_text, recorded_by_name)
    values
      (p_patient_id, r.allergen_code, r.substance, r.category, r.type, r.criticality, r.reactions,
       r.reaction_note, p_source, 'unverified', r.legacy_text,
       case when p_source = 'legacyImport' then 'Imported from the allergy text' end);
    v_count := v_count + 1;
  end loop;

  if v_negative and not exists (
    select 1 from public.patient_allergies pa
     where pa.patient_id = p_patient_id
       and pa.category in ('drug', 'other')
       and pa.clinical_status = 'active'
       and pa.verification_status not in ('refuted', 'enteredInError')
  ) then
    perform set_config('app.allergy_summary', 'on', true);
    update public.patients set allergy_status = 'nkda'
     where id = p_patient_id and allergy_status = 'unknown';
    perform set_config('app.allergy_summary', 'off', true);
  end if;
  return v_count;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6. The guard on each row
--
-- Security invoker on purpose: current_user is how it tells a client
-- (authenticated) from a server function such as the merge (the owner).
-- ---------------------------------------------------------------------------
create or replace function public.patient_allergies_guard()
returns trigger language plpgsql set search_path = public as $$
declare
  v_client   boolean := current_user in ('authenticated', 'anon');
  v_kind     text;
  v_name     text;
  v_dup      public.patient_allergies;
  v_changes  jsonb := '{}'::jsonb;
  v_rank_old integer;
  v_rank_new integer;
begin
  select name into v_name from public.profiles where id = auth.uid();

  if new.allergen_code is not null
     and (tg_op = 'INSERT' or new.allergen_code is distinct from old.allergen_code) then
    select kind, name into v_kind, new.substance
      from public.allergens where code = new.allergen_code;
    if not found then
      raise exception 'Unknown allergen %.', new.allergen_code using errcode = '22023';
    end if;
    new.category := case v_kind
      when 'food' then 'food'
      when 'material' then 'material'
      when 'environmental' then 'environment'
      when 'other' then 'other'
      else 'drug'
    end;
  end if;

  if new.verification_status in ('refuted', 'enteredInError')
     or new.clinical_status in ('inactive', 'resolved') then
    if tg_op = 'INSERT'
       or new.verification_status is distinct from old.verification_status
       or new.clinical_status is distinct from old.clinical_status then
      if nullif(trim(coalesce(new.status_reason, '')), '') is null then
        raise exception 'Say why this allergy is %.',
          case when new.verification_status = 'refuted' then 'refuted'
               when new.verification_status = 'enteredInError' then 'entered in error'
               else new.clinical_status end
          using errcode = 'P0001';
      end if;
    end if;
  end if;

  if tg_op = 'INSERT' then
    if new.verification_status = 'enteredInError' then
      raise exception 'A new allergy cannot be entered in error.' using errcode = 'P0001';
    end if;
    if v_client and new.verification_status in ('confirmed', 'refuted')
       and not public.has_permission('verify_allergy') then
      raise exception 'Confirming or refuting an allergy needs the verify_allergy permission.'
        using errcode = '42501';
    end if;
    new.recorded_at := coalesce(new.recorded_at, now());
    new.recorded_by_id := coalesce(new.recorded_by_id, auth.uid());
    new.recorded_by_name := coalesce(nullif(trim(new.recorded_by_name), ''), v_name);
    if new.verification_status in ('confirmed', 'refuted') then
      new.verified_at := now();
      new.verified_by_id := auth.uid();
      new.verified_by_name := v_name;
    end if;
    new.history := jsonb_build_array(jsonb_build_object(
      'at', now(), 'byId', auth.uid(), 'byName', coalesce(new.recorded_by_name, v_name),
      'action', 'recorded'));
    return new;
  end if;

  -- UPDATE
  if old.verification_status = 'enteredInError' then
    raise exception 'An allergy entered in error cannot be changed.' using errcode = 'P0001';
  end if;

  if new.patient_id is distinct from old.patient_id then
    if v_client then
      raise exception 'An allergy cannot be moved to another patient.' using errcode = '42501';
    end if;
    -- A merge. If the record it is joining already has this allergy, fold
    -- the two: the survivor keeps the worse of each, and this row goes
    -- inactive rather than tripping the one-active-entry index.
    if new.clinical_status = 'active' and new.verification_status not in ('refuted', 'enteredInError') then
      select * into v_dup from public.patient_allergies t
       where t.patient_id = new.patient_id
         and t.id <> new.id
         and t.clinical_status = 'active'
         and t.verification_status not in ('refuted', 'enteredInError')
         and ((new.allergen_code is not null and t.allergen_code = new.allergen_code)
           or (new.allergen_code is null and t.allergen_code is null
               and lower(trim(t.substance)) = lower(trim(new.substance))))
       limit 1;
      if found then
        v_rank_old := case v_dup.criticality when 'high' then 3 when 'unableToAssess' then 2 else 1 end;
        v_rank_new := case new.criticality when 'high' then 3 when 'unableToAssess' then 2 else 1 end;
        update public.patient_allergies t
           set criticality = case when v_rank_new > v_rank_old then new.criticality else t.criticality end,
               severity = case
                 when 'severe' in (t.severity, new.severity) then 'severe'
                 when 'moderate' in (t.severity, new.severity) then 'moderate'
                 else coalesce(t.severity, new.severity) end,
               reactions = array(select distinct x from unnest(t.reactions || new.reactions) x order by x),
               verification_status = case
                 when 'confirmed' in (t.verification_status, new.verification_status) then 'confirmed'
                 else t.verification_status end,
               note = nullif(concat_ws(E'\n', t.note, new.note), '')
         where t.id = v_dup.id;
        new.clinical_status := 'inactive';
        new.status_reason := 'Folded into the same allergy on the record it was merged into';
      end if;
    end if;
  end if;

  if new.verification_status is distinct from old.verification_status then
    if v_client and new.verification_status in ('confirmed', 'refuted', 'enteredInError')
       and not public.has_permission('verify_allergy') then
      raise exception 'Confirming, refuting or striking out an allergy needs the verify_allergy permission.'
        using errcode = '42501';
    end if;
    if new.verification_status in ('confirmed', 'refuted') then
      new.verified_at := now();
      new.verified_by_id := auth.uid();
      new.verified_by_name := v_name;
    end if;
  end if;

  -- What was recorded, and by whom, is not the editor's to rewrite.
  new.recorded_at := old.recorded_at;
  new.recorded_by_id := old.recorded_by_id;
  new.recorded_by_name := old.recorded_by_name;
  new.legacy_text := old.legacy_text;
  new.created_at := old.created_at;

  select coalesce(jsonb_object_agg(o.k, jsonb_build_object('from', o.v, 'to', n.v)), '{}'::jsonb)
    into v_changes
    from jsonb_each(to_jsonb(old)) o(k, v)
    join jsonb_each(to_jsonb(new)) n(k, v) on n.k = o.k
   where o.v is distinct from n.v
     and o.k not in ('history', 'updated_at', 'verified_at', 'verified_by_id', 'verified_by_name');
  if v_changes <> '{}'::jsonb then
    new.history := coalesce(old.history, '[]'::jsonb) || jsonb_build_array(jsonb_build_object(
      'at', now(), 'byId', auth.uid(), 'byName', v_name,
      'action', 'updated', 'reason', new.status_reason, 'changes', v_changes));
  else
    new.history := old.history;
  end if;
  return new;
end;
$$;

drop trigger if exists patient_allergies_guard on public.patient_allergies;
create trigger patient_allergies_guard
  before insert or update on public.patient_allergies
  for each row execute function public.patient_allergies_guard();

create or replace function public.patient_allergies_after_change()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op in ('UPDATE', 'DELETE') then
    perform public.refresh_patient_allergy_summary(old.patient_id);
  end if;
  if tg_op = 'INSERT' or (tg_op = 'UPDATE' and new.patient_id is distinct from old.patient_id) then
    perform public.refresh_patient_allergy_summary(new.patient_id);
  end if;
  return null;
end;
$$;

drop trigger if exists patient_allergies_after_change on public.patient_allergies;
create trigger patient_allergies_after_change
  after insert or update or delete on public.patient_allergies
  for each row execute function public.patient_allergies_after_change();

-- ---------------------------------------------------------------------------
-- 7. The patient's allergy fields are the summary's
-- ---------------------------------------------------------------------------
create or replace function public.patients_allergy_fields_guard()
returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(current_setting('app.allergy_summary', true), '') = 'on' then
    return new;
  end if;
  new.allergy_status := old.allergy_status;
  new.allergy_high_risk := old.allergy_high_risk;
  new.allergy_reviewed_at := old.allergy_reviewed_at;
  new.allergy_reviewed_by_id := old.allergy_reviewed_by_id;
  new.allergy_reviewed_by_name := old.allergy_reviewed_by_name;
  -- A client's text is imported after the write; a server function's is
  -- not the record (the merge's step 10), so the summary stands.
  if new.allergies is distinct from old.allergies and current_user not in ('authenticated', 'anon') then
    new.allergies := old.allergies;
  end if;
  return new;
end;
$$;

drop trigger if exists patients_allergy_fields_guard on public.patients;
create trigger patients_allergy_fields_guard
  before update on public.patients
  for each row execute function public.patients_allergy_fields_guard();

create or replace function public.patients_allergy_text_compat()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('app.allergy_summary', true), '') = 'on' or new.is_merged then
    return null;
  end if;
  if tg_op = 'UPDATE' and new.allergies is not distinct from old.allergies then
    return null;
  end if;
  if tg_op = 'INSERT' then
    -- A new patient's status is the summary's, whatever the insert said.
    perform set_config('app.allergy_summary', 'on', true);
    update public.patients
       set allergy_status = 'unknown', allergy_high_risk = false,
           allergy_reviewed_at = null, allergy_reviewed_by_id = null, allergy_reviewed_by_name = null
     where id = new.id
       and (allergy_status <> 'unknown' or allergy_high_risk or allergy_reviewed_at is not null);
    perform set_config('app.allergy_summary', 'off', true);
  end if;
  if nullif(trim(coalesce(new.allergies, '')), '') is not null then
    perform public.import_legacy_allergies(new.id, new.allergies, 'legacyImport');
  end if;
  perform public.refresh_patient_allergy_summary(new.id);
  return null;
end;
$$;

drop trigger if exists patients_allergy_text_compat on public.patients;
create trigger patients_allergy_text_compat
  after insert or update of allergies on public.patients
  for each row execute function public.patients_allergy_text_compat();

-- ---------------------------------------------------------------------------
-- 8. Saying there are none, and saying the list was checked
-- ---------------------------------------------------------------------------
create or replace function public.set_patient_allergy_status(p_patient_id uuid, p_status text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_permission('record_allergy') then
    raise exception 'Recording allergies needs the record_allergy permission.' using errcode = '42501';
  end if;
  if p_status not in ('unknown', 'nkda') then
    raise exception 'The status is unknown or nkda; record an allergy to say there is one.'
      using errcode = '22023';
  end if;
  if p_status = 'nkda' and exists (
    select 1 from public.patient_allergies pa
     where pa.patient_id = p_patient_id
       and pa.category in ('drug', 'other')
       and pa.clinical_status = 'active'
       and pa.verification_status not in ('refuted', 'enteredInError')
  ) then
    raise exception 'This patient has a drug allergy on the record. Refute or inactivate it before recording NKDA.'
      using errcode = 'P0001';
  end if;
  perform set_config('app.allergy_summary', 'on', true);
  update public.patients
     set allergy_status = p_status,
         allergy_reviewed_at = now(),
         allergy_reviewed_by_id = auth.uid(),
         allergy_reviewed_by_name = (select name from public.profiles where id = auth.uid())
   where id = p_patient_id;
  if not found then
    raise exception 'No patient %.', p_patient_id using errcode = 'P0002';
  end if;
  perform set_config('app.allergy_summary', 'off', true);
  perform public.refresh_patient_allergy_summary(p_patient_id);
end;
$$;

create or replace function public.review_patient_allergies(p_patient_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.has_permission('record_allergy') then
    raise exception 'Recording allergies needs the record_allergy permission.' using errcode = '42501';
  end if;
  perform set_config('app.allergy_summary', 'on', true);
  update public.patients
     set allergy_reviewed_at = now(),
         allergy_reviewed_by_id = auth.uid(),
         allergy_reviewed_by_name = (select name from public.profiles where id = auth.uid())
   where id = p_patient_id;
  if not found then
    raise exception 'No patient %.', p_patient_id using errcode = 'P0002';
  end if;
  perform set_config('app.allergy_summary', 'off', true);
end;
$$;

-- The summary and the importer write around RLS; nobody calls them directly.
revoke all on function public.refresh_patient_allergy_summary(uuid) from public;
revoke all on function public.import_legacy_allergies(uuid, text, text) from public;
do $$
begin
  execute 'revoke all on function public.refresh_patient_allergy_summary(uuid) from anon, authenticated';
  execute 'revoke all on function public.import_legacy_allergies(uuid, text, text) from anon, authenticated';
exception when undefined_object then
  null;
end $$;
grant execute on function public.set_patient_allergy_status(uuid, text) to authenticated;
grant execute on function public.review_patient_allergies(uuid) to authenticated;
grant execute on function public.resolve_allergen_codes(text) to authenticated;
grant execute on function public.parse_allergy_text(text) to authenticated;

-- ---------------------------------------------------------------------------
-- 9. Permissions
--
-- record_allergy: anyone who takes a history. verify_allergy: whoever can
-- stand behind it - confirm it, refute it, or strike it out as entered in
-- error.
-- ---------------------------------------------------------------------------
update public.roles
   set permissions = (
         select array_agg(distinct code order by code)
           from unnest(permissions || array['record_allergy']) as code),
       updated_at = now()
 where id in ('admin', 'doctor', 'surgeon', 'anesthetist', 'nurse', 'pharmacist');

update public.roles
   set permissions = (
         select array_agg(distinct code order by code)
           from unnest(permissions || array['verify_allergy']) as code),
       updated_at = now()
 where id in ('admin', 'doctor', 'surgeon', 'anesthetist', 'pharmacist');

-- ---------------------------------------------------------------------------
-- 10. Who reads and writes
-- ---------------------------------------------------------------------------
alter table public.patient_allergies enable row level security;

drop policy if exists patient_allergies_select on public.patient_allergies;
create policy patient_allergies_select on public.patient_allergies
  for select using (public.is_active_user());
drop policy if exists patient_allergies_insert on public.patient_allergies;
create policy patient_allergies_insert on public.patient_allergies
  for insert with check (public.has_permission('record_allergy'));
drop policy if exists patient_allergies_update on public.patient_allergies;
create policy patient_allergies_update on public.patient_allergies
  for update using (public.has_permission('record_allergy'))
  with check (public.has_permission('record_allergy'));
drop policy if exists patient_allergies_delete on public.patient_allergies;
create policy patient_allergies_delete on public.patient_allergies
  for delete using (public.has_permission('delete_records'));

alter table public.patient_allergies replica identity full;
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'patient_allergies'
  ) then
    alter publication supabase_realtime add table public.patient_allergies;
  end if;
exception when undefined_object then
  raise notice 'No supabase_realtime publication; patient_allergies is not streamed.';
end $$;

-- ---------------------------------------------------------------------------
-- 11. The free text already on file
-- ---------------------------------------------------------------------------
do $$
declare
  p record;
begin
  for p in
    select id, allergies from public.patients
     where not is_merged and nullif(trim(coalesce(allergies, '')), '') is not null
  loop
    perform public.import_legacy_allergies(p.id, p.allergies, 'legacyImport');
    perform public.refresh_patient_allergy_summary(p.id);
  end loop;
end $$;

notify pgrst, 'reload schema';
