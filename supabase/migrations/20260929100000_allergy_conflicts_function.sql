-- =============================================================================
-- allergy_conflicts(): which of a patient's allergies a drug runs into
-- =============================================================================
-- Phase 4 of the structured allergy record (docs/allergy-design.md). The
-- same rules, word for word, are AllergyConflictEngine in
-- lib/data/services/allergy_conflict_engine.dart, which the app runs as the
-- drug is picked; this is what the server runs on every order in phase 5.
-- test/fixtures/allergy_conflict_scenarios.json is checked against both.
--
-- A drug's codes are its formulary product's allergen tags, or - off the
-- formulary, or untagged - whatever its names resolve to in the catalog.
-- Each allergy that counts (active, not refuted, not entered in error) is
-- compared with each code:
--
--   exact          the same code
--   classMember    one is in the other's lineage, or they share a class
--                  marked class_effect (amoxicillin, ampicillin)
--   crossReactive  a cross-reactivity rule links the two lineages
--   nameMatch      an allergy the catalog cannot read, whose words appear
--                  in the drug's name
--
-- and the tier is set once, here and in the engine:
--
--   info      an intolerance
--   warning   a cross-reaction, or any other match without a severe history
--   hardStop  an exact, class or name match with a severe history:
--             criticality high, severity severe, or a severe reaction
--
-- Unverified entries keep their tier; the app labels them. Each allergy
-- gives at most one row, its worst match.
--
-- DATABASE IMPACT: functions only. resolve_allergen_codes is redefined on
-- top of allergen_codes_in with the same signature and result.

-- Every catalog code [p_text] names, as whole words, without dropping a
-- member whose class is also named (a drug's name is read this way).
create or replace function public.allergen_codes_in(p_text text)
returns text[]
language plpgsql stable set search_path = public as $$
declare
  v_text  text := lower(coalesce(p_text, ''));
  v_found text[] := '{}';
  a       record;
  t       text;
begin
  if trim(v_text) = '' then
    return v_found;
  end if;
  for a in select al.code, al.name, al.synonyms from public.allergens al where al.is_active loop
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
  return v_found;
end;
$$;

-- [p_code] then each class above it, nearest first.
create or replace function public.allergen_lineage(p_code text)
returns text[]
language sql stable set search_path = public as $$
  with recursive up(code, depth) as (
    select p_code, 0
    union all
    select a.parent_code, up.depth + 1
      from public.allergens a join up on a.code = up.code
     where a.parent_code is not null and up.depth < 50
  )
  select array_agg(code order by depth) from up;
$$;

-- As a record means it: a code whose class is also named is dropped.
create or replace function public.resolve_allergen_codes(p_text text)
returns text[]
language sql stable set search_path = public as $$
  with found as (select unnest(public.allergen_codes_in(p_text)) as c)
  select coalesce(array_agg(f.c), '{}')
    from found f
   where not exists (
     select 1 from found other
      where other.c <> f.c and other.c = any (public.allergen_lineage(f.c))
   );
$$;

create or replace function public.allergen_name(p_code text)
returns text
language sql stable set search_path = public as $$
  select coalesce((select al.name from public.allergens al where al.code = p_code), p_code);
$$;

-- A drug's allergen codes: the product's tags, else what its names say.
create or replace function public.drug_allergen_codes(p_drug_product_id uuid, p_names text[])
returns text[]
language plpgsql stable set search_path = public as $$
declare
  v_codes text[];
begin
  if p_drug_product_id is not null then
    select array_agg(dpa.allergen_code order by dpa.allergen_code) into v_codes
      from public.drug_product_allergens dpa where dpa.drug_product_id = p_drug_product_id;
    if cardinality(v_codes) > 0 then
      return v_codes;
    end if;
  end if;
  select coalesce(array_agg(distinct c), '{}') into v_codes
    from unnest(coalesce(p_names, '{}')) n, unnest(public.allergen_codes_in(n)) c;
  return v_codes;
end;
$$;

-- The words of an uncoded allergy worth looking for in a drug name, plural
-- stripped. The noise words describe a reaction or the record, never a
-- substance; AllergyConflictEngine.noiseWords.
create or replace function public.allergy_name_tokens(p_text text)
returns text[]
language sql immutable as $$
  select coalesce(array_agg(case when w ~ 's$' and length(w) > 4 then left(w, -1) else w end), '{}')
    from regexp_split_to_table(lower(coalesce(p_text, '')), '[^a-z0-9]+') w
   where length(w) >= 4
     and w <> all (array[
       'allergy', 'allergies', 'allergic', 'reaction', 'reactions', 'rash', 'mild', 'moderate',
       'severe', 'anaphylaxis', 'anaphylactic', 'known', 'unknown', 'drug', 'drugs', 'nkda', 'none',
       'other', 'others', 'tablet', 'tablets', 'injection', 'oral', 'based', 'vaccine', 'vaccines',
       'media', 'material', 'materials', 'sting', 'stings', 'tape', 'adhesive', 'food', 'foods', 'with',
       'from', 'causes', 'caused', 'gives', 'swelling', 'itching', 'hives', 'urticaria', 'angioedema',
       'nausea', 'vomiting', 'intolerance', 'sensitivity', 'reported', 'suspected', 'possible',
       'childhood', 'unverified']);
$$;

-- The tier rule. The severe reactions are AllergyReaction.isSevere.
create or replace function public.allergy_conflict_tier(
  p_type text, p_criticality text, p_severity text, p_reactions text[], p_kind text
) returns text
language sql immutable as $$
  select case
    when p_type = 'intolerance' then 'info'
    when p_kind = 'crossReactive' then 'warning'
    when p_criticality = 'high'
      or p_severity = 'severe'
      or p_reactions && array['anaphylaxis', 'angioedema', 'bronchospasm', 'hypotension', 'sjsTen', 'dress']
      then 'hardStop'
    else 'warning'
  end;
$$;

-- How long a hard stop's reason has to be. AllergyConflictEngine.minHardStopReason.
create or replace function public.allergy_override_min_reason() returns integer
language sql immutable as $$ select 8 $$;

-- One row per allergy the drug runs into, unsorted. allergy_conflicts()
-- below is the one to call.
create or replace function public.allergy_conflicts_unsorted(
  p_patient_id uuid,
  p_drug_product_id uuid,
  p_medication_name text,
  p_generic_name text
) returns table (
  patient_allergy_id  uuid,
  substance           text,
  allergen_code       text,
  drug_allergen_code  text,
  match_kind          text,
  tier                text,
  cross_risk          text,
  criticality         text,
  reactions           text[],
  verification_status text,
  explanation         text
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_names  text[] := array_remove(array[
             lower(trim(coalesce(p_medication_name, ''))),
             lower(trim(coalesce(p_generic_name, '')))], '');
  v_drug   text[];
  a        record;
  r        record;
  p        text;
  d        text;
  tok      text;
  v_pcodes text[];
  v_pline  text[];
  v_dline  text[];
  v_shared text;
  c_kind   text;
  c_risk   text;
  c_why    text;
  b_kind   text;
  b_code   text;
  b_risk   text;
  b_why    text;
begin
  v_drug := public.drug_allergen_codes(p_drug_product_id, v_names);

  for a in
    select pa.* from public.patient_allergies pa
     where pa.patient_id = p_patient_id
       and pa.clinical_status = 'active'
       and pa.verification_status not in ('refuted', 'enteredInError')
     order by pa.recorded_at
  loop
    b_kind := null; b_code := null; b_risk := null; b_why := null;
    v_pcodes := case when a.allergen_code is not null then array[a.allergen_code]
                     else public.resolve_allergen_codes(a.substance) end;

    foreach p in array v_pcodes loop
      v_pline := public.allergen_lineage(p);
      foreach d in array v_drug loop
        v_dline := public.allergen_lineage(d);
        c_kind := null; c_risk := null; c_why := null; v_shared := null;
        if p = d then
          c_kind := 'exact';
          c_why := 'The allergy is to ' || public.allergen_name(d) || '.';
        elsif p = any (v_dline) then
          c_kind := 'classMember';
          c_why := public.allergen_name(d) || ' is one of the ' || public.allergen_name(p) || '.';
        elsif d = any (v_pline) then
          c_kind := 'classMember';
          c_why := public.allergen_name(p) || ' is one of the ' || public.allergen_name(d) || '.';
        else
          select x.code into v_shared
            from unnest(v_pline[2:]) with ordinality as x(code, i)
            join public.allergens al on al.code = x.code and al.class_effect
           where x.code = any (v_dline[2:])
           order by x.i
           limit 1;
          if v_shared is not null then
            c_kind := 'classMember';
            c_why := public.allergen_name(d) || ' and ' || public.allergen_name(p) || ' are both '
                     || public.allergen_name(v_shared) || ': an allergy to one is taken as an allergy to all.';
          else
            for r in
              select x.from_code, x.to_code, x.risk, x.note
                from public.allergen_cross_reactivity x
               where x.from_code = any (v_pline) and x.to_code = any (v_dline)
               order by case x.risk when 'high' then 2 when 'moderate' then 1 else 0 end desc
               limit 1
            loop
              c_kind := 'crossReactive';
              c_risk := r.risk;
              c_why := 'Cross-reactivity, ' || public.allergen_name(r.from_code) || ' to '
                       || public.allergen_name(r.to_code) || ' (' || r.risk || ' risk): ' || r.note;
            end loop;
          end if;
        end if;

        if c_kind is not null and (
             b_kind is null
             or (case c_kind when 'exact' then 3 when 'classMember' then 2 when 'nameMatch' then 1 else 0 end)
              > (case b_kind when 'exact' then 3 when 'classMember' then 2 when 'nameMatch' then 1 else 0 end)
             or (c_kind = b_kind and c_risk is not null and (b_risk is null or
                   (case c_risk when 'high' then 2 when 'moderate' then 1 else 0 end)
                 > (case b_risk when 'high' then 2 when 'moderate' then 1 else 0 end)))) then
          b_kind := c_kind; b_code := d; b_risk := c_risk; b_why := c_why;
        end if;
      end loop;
    end loop;

    if b_kind is null and cardinality(v_pcodes) = 0 then
      foreach tok in array public.allergy_name_tokens(a.substance) loop
        if exists (select 1 from unnest(v_names) n where position(tok in n) > 0) then
          b_kind := 'nameMatch';
          b_why := 'The allergy was recorded as "' || a.substance || '", and "' || tok || '" is in the drug''s name.';
          exit;
        end if;
      end loop;
    end if;

    continue when b_kind is null;
    patient_allergy_id := a.id;
    substance := a.substance;
    allergen_code := a.allergen_code;
    drug_allergen_code := b_code;
    match_kind := b_kind;
    tier := public.allergy_conflict_tier(a.type, a.criticality, a.severity, a.reactions, b_kind);
    cross_risk := b_risk;
    criticality := a.criticality;
    reactions := a.reactions;
    verification_status := a.verification_status;
    explanation := b_why;
    return next;
  end loop;
end;
$$;

-- Worst first: hardStop, then warning, then info; within a tier, the
-- closer match first.
create or replace function public.allergy_conflicts(
  p_patient_id uuid,
  p_drug_product_id uuid default null,
  p_medication_name text default null,
  p_generic_name text default null
) returns table (
  patient_allergy_id  uuid,
  substance           text,
  allergen_code       text,
  drug_allergen_code  text,
  match_kind          text,
  tier                text,
  cross_risk          text,
  criticality         text,
  reactions           text[],
  verification_status text,
  explanation         text
)
language sql stable security definer set search_path = public as $$
  select t.*
    from public.allergy_conflicts_unsorted(p_patient_id, p_drug_product_id, p_medication_name, p_generic_name) t
   order by (case t.tier when 'hardStop' then 2 when 'warning' then 1 else 0 end) desc,
            (case t.match_kind when 'exact' then 3 when 'classMember' then 2 when 'nameMatch' then 1 else 0 end) desc;
$$;

grant execute on function public.allergy_conflicts(uuid, uuid, text, text) to authenticated;
grant execute on function public.allergen_lineage(text) to authenticated;
grant execute on function public.allergen_codes_in(text) to authenticated;

notify pgrst, 'reload schema';
