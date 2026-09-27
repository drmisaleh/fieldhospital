-- =============================================================================
-- The allergen catalog, and which formulary products contain what
-- =============================================================================
-- Phase 1 of the structured allergy record (docs/allergy-design.md). Until
-- now an allergy was a line of free text on the patient and the only link to
-- a drug was a hard-coded list of name fragments in the app
-- (AllergyCheck, lib/data/services/allergy_check_service.dart). Nothing here
-- changes prescribing yet; it gives the later phases codes to match on:
--
--   allergens                  one row per thing a patient can be allergic
--                              to: a drug, a drug class, an excipient, a
--                              food, a material. A single-parent tree -
--                              amoxicillin -> penicillins -> beta_lactams -
--                              where class_effect on a class means an allergy
--                              to one member counts for all of them.
--   allergen_cross_reactivity  known cross-reactions between parts of the
--                              tree, directional, with a risk and a note.
--   drug_product_allergens     which allergens each formulary product
--                              contains; a combination product has a row per
--                              ingredient.
--
-- Codes are the primary key because they are persisted: on patient allergy
-- rows and in each order's conflict snapshot. Renaming one is a data
-- migration. The Dart seed in lib/data/models/allergen_catalog.dart is this
-- seed; test/allergen_catalog_parity_test.dart holds them together.
--
-- Deliberately not seeded, because the evidence is against them and an alert
-- that is always wrong trains people to override alerts: sulfonamide
-- antibiotics to non-antibiotic sulfonamides (furosemide), shellfish to
-- iodinated contrast, egg or soy to propofol. Adrenaline and noradrenaline
-- are not tagged with sulfites: sulfite sensitivity is no reason to withhold
-- adrenaline in anaphylaxis. A pharmacist should review the formulary tags
-- against local stock; each is editable in Settings.
--
-- Read by any active user; written with configure_facility, like the rest of
-- the formulary. Edits to allergens go to audit_events.
--
-- DATABASE IMPACT: three new tables of a few hundred rows between them. No
-- existing table changes.

-- ---------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------
create table if not exists public.allergens (
  code          text primary key check (code ~ '^[a-z][a-z0-9_]*$'),
  name          text not null check (length(trim(name)) > 0),
  kind          text not null check (kind in (
                  'drugClass', 'drugIngredient', 'excipient', 'food',
                  'material', 'environmental', 'other')),
  parent_code   text references public.allergens (code),
  class_effect  boolean not null default false,
  synonyms      text[] not null default '{}',
  snomed_code   text,
  is_active     boolean not null default true,
  sort_order    integer not null default 0,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  history       jsonb not null default '[]'::jsonb,
  constraint allergens_not_own_parent check (parent_code is distinct from code)
);

comment on table public.allergens is
  'The allergen catalog: drugs, drug classes, excipients, foods, materials. A single-parent tree; codes are persisted and never renamed.';
comment on column public.allergens.class_effect is
  'An allergy to one member of this class counts as an allergy to all of them.';
comment on column public.allergens.synonyms is
  'Other words for it, lower case: brands, spellings, what patients say. Used to code free text.';

create index if not exists allergens_parent_code_idx on public.allergens (parent_code);

create table if not exists public.allergen_cross_reactivity (
  from_code   text not null references public.allergens (code),
  to_code     text not null references public.allergens (code),
  risk        text not null check (risk in ('low', 'moderate', 'high')),
  note        text not null,
  created_at  timestamptz not null default now(),
  primary key (from_code, to_code)
);

comment on table public.allergen_cross_reactivity is
  'Known cross-reactions: an allergy to anything under from_code puts anything under to_code at risk. Directional.';

create table if not exists public.drug_product_allergens (
  drug_product_id  uuid not null references public.drug_products (id) on delete cascade,
  allergen_code    text not null references public.allergens (code),
  created_at       timestamptz not null default now(),
  created_by       uuid default auth.uid(),
  primary key (drug_product_id, allergen_code)
);

comment on table public.drug_product_allergens is
  'The allergens a formulary product contains. A combination product has one row per ingredient.';

create index if not exists drug_product_allergens_code_idx
  on public.drug_product_allergens (allergen_code);

-- ---------------------------------------------------------------------------
-- 2. The tree stays a tree
-- ---------------------------------------------------------------------------
create or replace function public.allergens_no_cycle()
returns trigger language plpgsql as $$
begin
  if new.parent_code is null then
    return new;
  end if;
  if exists (
    with recursive up(code, depth) as (
      select a.parent_code, 1 from public.allergens a where a.code = new.parent_code
      union all
      select a.parent_code, up.depth + 1
        from public.allergens a join up on a.code = up.code
       where up.code is not null and up.depth < 50
    )
    select 1 from up where code = new.code
  ) or new.parent_code = new.code then
    raise exception 'Allergen % cannot sit under %: that would make a loop.', new.code, new.parent_code
      using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists allergens_no_cycle on public.allergens;
create trigger allergens_no_cycle
  before insert or update of parent_code on public.allergens
  for each row execute function public.allergens_no_cycle();

drop trigger if exists allergens_touch_updated_at on public.allergens;
create trigger allergens_touch_updated_at
  before update on public.allergens
  for each row execute function public.touch_updated_at();

-- divert_history_to_audit keys on id; the catalog keys on code.
create or replace function public.allergens_divert_history()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if jsonb_typeof(new.history) = 'array' and jsonb_array_length(new.history) > 0 then
    insert into public.audit_events
      (entity_type, entity_id, event_id, occurred_at, user_id, user_name, action, reason, changes)
    select tg_table_name,
           new.code,
           coalesce(nullif(e->>'eventId', ''), 'gen_' || md5(e::text)),
           coalesce((e->>'timestamp')::timestamptz, now()),
           coalesce(e->>'userId', ''),
           coalesce(e->>'userName', ''),
           coalesce(e->>'action', 'update'),
           e->>'reason',
           case when jsonb_typeof(e->'changes') = 'object' then e->'changes' end
      from jsonb_array_elements(new.history) e
    on conflict (entity_type, entity_id, event_id) do nothing;
  end if;
  new.history := '[]'::jsonb;
  return new;
end;
$$;

drop trigger if exists allergens_divert_history on public.allergens;
create trigger allergens_divert_history
  before insert or update on public.allergens
  for each row execute function public.allergens_divert_history();

-- ---------------------------------------------------------------------------
-- 3. Tagging a product: the whole set at once, on the product's audit trail
-- ---------------------------------------------------------------------------
create or replace function public.set_drug_product_allergens(
  p_drug_product_id uuid,
  p_codes text[]
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_before text[];
  v_after  text[];
  v_unknown text;
begin
  if not public.has_permission('configure_facility') then
    raise exception 'Only someone who configures the facility can change a product''s allergens.'
      using errcode = '42501';
  end if;
  if not exists (select 1 from public.drug_products where id = p_drug_product_id) then
    raise exception 'No formulary product %.', p_drug_product_id using errcode = 'P0002';
  end if;

  select c into v_unknown
    from unnest(coalesce(p_codes, '{}')) c
   where not exists (select 1 from public.allergens a where a.code = c)
   limit 1;
  if v_unknown is not null then
    raise exception 'Unknown allergen %.', v_unknown using errcode = '22023';
  end if;

  select coalesce(array_agg(allergen_code order by allergen_code), '{}') into v_before
    from public.drug_product_allergens where drug_product_id = p_drug_product_id;
  select coalesce(array_agg(distinct c order by c), '{}') into v_after
    from unnest(coalesce(p_codes, '{}')) c;

  if v_before = v_after then
    return;
  end if;

  delete from public.drug_product_allergens
   where drug_product_id = p_drug_product_id
     and allergen_code <> all (v_after);
  insert into public.drug_product_allergens (drug_product_id, allergen_code)
  select p_drug_product_id, c from unnest(v_after) c
  on conflict do nothing;

  update public.drug_products
     set history = jsonb_build_array(jsonb_build_object(
           'eventId', gen_random_uuid()::text,
           'timestamp', now(),
           'userId', coalesce(auth.uid()::text, ''),
           'userName', coalesce((select name from public.profiles where id = auth.uid()), ''),
           'action', 'allergens',
           'reason', 'Allergen tags changed',
           'changes', jsonb_build_object(
             'allergens', jsonb_build_object('from', to_jsonb(v_before), 'to', to_jsonb(v_after)))))
   where id = p_drug_product_id;
end;
$$;

revoke all on function public.set_drug_product_allergens(uuid, text[]) from public;
grant execute on function public.set_drug_product_allergens(uuid, text[]) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Who reads and writes
-- ---------------------------------------------------------------------------
alter table public.allergens enable row level security;
alter table public.allergen_cross_reactivity enable row level security;
alter table public.drug_product_allergens enable row level security;

do $$
declare
  t text;
begin
  foreach t in array array['allergens', 'allergen_cross_reactivity', 'drug_product_allergens'] loop
    execute format('drop policy if exists %I_select on public.%I', t, t);
    execute format(
      'create policy %I_select on public.%I for select using (public.is_active_user())', t, t);
    execute format('drop policy if exists %I_write on public.%I', t, t);
    execute format(
      'create policy %I_write on public.%I for all
         using (public.has_permission(''configure_facility''))
         with check (public.has_permission(''configure_facility''))', t, t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 5. Realtime
-- ---------------------------------------------------------------------------
alter table public.allergens replica identity full;
alter table public.allergen_cross_reactivity replica identity full;
alter table public.drug_product_allergens replica identity full;

do $$
declare
  t text;
begin
  foreach t in array array['allergens', 'allergen_cross_reactivity', 'drug_product_allergens'] loop
    if not exists (
      select 1 from pg_publication_tables
       where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
exception when undefined_object then
  raise notice 'No supabase_realtime publication; the allergen catalog is not streamed.';
end $$;

-- ---------------------------------------------------------------------------
-- 6. The seed (parents before children)
-- ---------------------------------------------------------------------------
insert into public.allergens
  (code, name, kind, parent_code, class_effect, synonyms, sort_order)
values
  ('beta_lactams', 'Beta-lactam antibiotics', 'drugClass', null, false, array['beta-lactam', 'beta lactam', 'betalactam'], 100),
  ('penicillins', 'Penicillins', 'drugClass', 'beta_lactams', true, array['penicillin', 'pcn'], 110),
  ('benzylpenicillin', 'Benzylpenicillin', 'drugIngredient', 'penicillins', false, array['penicillin g', 'pen g', 'crystapen'], 111),
  ('phenoxymethylpenicillin', 'Phenoxymethylpenicillin', 'drugIngredient', 'penicillins', false, array['penicillin v', 'pen v'], 112),
  ('benzathine_benzylpenicillin', 'Benzathine benzylpenicillin', 'drugIngredient', 'penicillins', false, array['benzathine penicillin', 'bicillin', 'extencilline'], 113),
  ('ampicillin', 'Ampicillin', 'drugIngredient', 'penicillins', false, '{}'::text[], 114),
  ('amoxicillin', 'Amoxicillin', 'drugIngredient', 'penicillins', false, array['amoxycillin', 'amoxil', 'augmentin', 'co-amoxiclav', 'coamoxiclav', 'amoxiclav'], 115),
  ('cloxacillin', 'Cloxacillin', 'drugIngredient', 'penicillins', false, '{}'::text[], 116),
  ('flucloxacillin', 'Flucloxacillin', 'drugIngredient', 'penicillins', false, array['floxapen'], 117),
  ('piperacillin', 'Piperacillin', 'drugIngredient', 'penicillins', false, array['piperacillin-tazobactam', 'pip-tazo', 'tazocin'], 118),
  ('cephalosporins', 'Cephalosporins', 'drugClass', 'beta_lactams', false, array['cephalosporin'], 130),
  ('cefazolin', 'Cefazolin', 'drugIngredient', 'cephalosporins', false, array['cephazolin', 'ancef'], 131),
  ('cefalexin', 'Cefalexin', 'drugIngredient', 'cephalosporins', false, array['cephalexin', 'keflex'], 132),
  ('cefuroxime', 'Cefuroxime', 'drugIngredient', 'cephalosporins', false, array['zinnat'], 133),
  ('ceftriaxone', 'Ceftriaxone', 'drugIngredient', 'cephalosporins', false, array['rocephin'], 134),
  ('ceftazidime', 'Ceftazidime', 'drugIngredient', 'cephalosporins', false, array['fortum'], 135),
  ('cefixime', 'Cefixime', 'drugIngredient', 'cephalosporins', false, '{}'::text[], 136),
  ('carbapenems', 'Carbapenems', 'drugClass', 'beta_lactams', false, array['carbapenem'], 140),
  ('meropenem', 'Meropenem', 'drugIngredient', 'carbapenems', false, '{}'::text[], 141),
  ('imipenem', 'Imipenem', 'drugIngredient', 'carbapenems', false, array['imipenem-cilastatin'], 142),
  ('monobactams', 'Monobactams', 'drugClass', 'beta_lactams', false, array['monobactam'], 145),
  ('aztreonam', 'Aztreonam', 'drugIngredient', 'monobactams', false, '{}'::text[], 146),
  ('clavulanic_acid', 'Clavulanic acid', 'drugIngredient', 'beta_lactams', false, array['clavulanate', 'augmentin', 'co-amoxiclav', 'coamoxiclav', 'amoxiclav'], 150),
  ('aminoglycosides', 'Aminoglycosides', 'drugClass', null, true, array['aminoglycoside'], 200),
  ('gentamicin', 'Gentamicin', 'drugIngredient', 'aminoglycosides', false, array['garamycin'], 201),
  ('amikacin', 'Amikacin', 'drugIngredient', 'aminoglycosides', false, '{}'::text[], 202),
  ('nitroimidazoles', 'Nitroimidazoles', 'drugClass', null, true, array['nitroimidazole'], 210),
  ('metronidazole', 'Metronidazole', 'drugIngredient', 'nitroimidazoles', false, array['flagyl'], 211),
  ('tinidazole', 'Tinidazole', 'drugIngredient', 'nitroimidazoles', false, '{}'::text[], 212),
  ('fluoroquinolones', 'Fluoroquinolones', 'drugClass', null, true, array['fluoroquinolone', 'quinolone'], 220),
  ('ciprofloxacin', 'Ciprofloxacin', 'drugIngredient', 'fluoroquinolones', false, array['cipro', 'ciproxin'], 221),
  ('levofloxacin', 'Levofloxacin', 'drugIngredient', 'fluoroquinolones', false, '{}'::text[], 222),
  ('moxifloxacin', 'Moxifloxacin', 'drugIngredient', 'fluoroquinolones', false, '{}'::text[], 223),
  ('tetracyclines', 'Tetracyclines', 'drugClass', null, true, '{}'::text[], 230),
  ('doxycycline', 'Doxycycline', 'drugIngredient', 'tetracyclines', false, '{}'::text[], 231),
  ('tetracycline', 'Tetracycline', 'drugIngredient', 'tetracyclines', false, '{}'::text[], 232),
  ('macrolides', 'Macrolides', 'drugClass', null, true, array['macrolide'], 240),
  ('erythromycin', 'Erythromycin', 'drugIngredient', 'macrolides', false, '{}'::text[], 241),
  ('azithromycin', 'Azithromycin', 'drugIngredient', 'macrolides', false, array['zithromax'], 242),
  ('clarithromycin', 'Clarithromycin', 'drugIngredient', 'macrolides', false, '{}'::text[], 243),
  ('sulfonamide_antibiotics', 'Sulfonamide antibiotics', 'drugClass', null, true, array['sulfa', 'sulpha', 'sulfonamide', 'sulphonamide', 'sulfa drug', 'sulpha drug'], 250),
  ('sulfamethoxazole', 'Sulfamethoxazole', 'drugIngredient', 'sulfonamide_antibiotics', false, array['sulphamethoxazole', 'co-trimoxazole', 'cotrimoxazole', 'bactrim', 'septrin'], 251),
  ('sulfadiazine', 'Sulfadiazine', 'drugIngredient', 'sulfonamide_antibiotics', false, array['sulphadiazine'], 252),
  ('silver_sulfadiazine', 'Silver sulfadiazine', 'drugIngredient', 'sulfonamide_antibiotics', false, array['silver sulphadiazine', 'flamazine', 'silvadene'], 253),
  ('trimethoprim', 'Trimethoprim', 'drugIngredient', null, false, array['co-trimoxazole', 'cotrimoxazole', 'bactrim', 'septrin'], 260),
  ('vancomycin', 'Vancomycin', 'drugIngredient', null, false, '{}'::text[], 270),
  ('clindamycin', 'Clindamycin', 'drugIngredient', null, false, array['dalacin'], 275),
  ('nsaids', 'NSAIDs', 'drugClass', null, true, array['nsaid', 'non-steroidal anti-inflammatory', 'anti-inflammatory', 'anti-inflammatories'], 300),
  ('ibuprofen', 'Ibuprofen', 'drugIngredient', 'nsaids', false, array['brufen', 'advil', 'nurofen'], 301),
  ('diclofenac', 'Diclofenac', 'drugIngredient', 'nsaids', false, array['voltaren', 'voltarol'], 302),
  ('ketorolac', 'Ketorolac', 'drugIngredient', 'nsaids', false, array['toradol'], 303),
  ('naproxen', 'Naproxen', 'drugIngredient', 'nsaids', false, '{}'::text[], 304),
  ('indometacin', 'Indometacin', 'drugIngredient', 'nsaids', false, array['indomethacin'], 305),
  ('mefenamic_acid', 'Mefenamic acid', 'drugIngredient', 'nsaids', false, array['ponstan'], 306),
  ('acetylsalicylic_acid', 'Acetylsalicylic acid (aspirin)', 'drugIngredient', 'nsaids', false, array['aspirin', 'asa'], 307),
  ('coxibs', 'COX-2 inhibitors', 'drugClass', null, false, array['coxib', 'cox-2 inhibitor', 'cox2 inhibitor'], 320),
  ('celecoxib', 'Celecoxib', 'drugIngredient', 'coxibs', false, array['celebrex'], 321),
  ('etoricoxib', 'Etoricoxib', 'drugIngredient', 'coxibs', false, '{}'::text[], 322),
  ('pyrazolones', 'Pyrazolones', 'drugClass', null, false, '{}'::text[], 330),
  ('metamizole', 'Metamizole', 'drugIngredient', 'pyrazolones', false, array['dipyrone', 'novalgin', 'analgin'], 331),
  ('paracetamol', 'Paracetamol', 'drugIngredient', null, false, array['acetaminophen', 'panadol', 'tylenol', 'apap'], 340),
  ('opioids', 'Opioids', 'drugClass', null, false, array['opioid', 'opiate', 'narcotic'], 400),
  ('opioids_morphinan', 'Morphine-type opioids', 'drugClass', 'opioids', true, '{}'::text[], 410),
  ('morphine', 'Morphine', 'drugIngredient', 'opioids_morphinan', false, '{}'::text[], 411),
  ('codeine', 'Codeine', 'drugIngredient', 'opioids_morphinan', false, '{}'::text[], 412),
  ('hydromorphone', 'Hydromorphone', 'drugIngredient', 'opioids_morphinan', false, '{}'::text[], 413),
  ('oxycodone', 'Oxycodone', 'drugIngredient', 'opioids_morphinan', false, '{}'::text[], 414),
  ('diamorphine', 'Diamorphine', 'drugIngredient', 'opioids_morphinan', false, '{}'::text[], 415),
  ('opioids_phenylpiperidine', 'Fentanyl and pethidine-type opioids', 'drugClass', 'opioids', false, '{}'::text[], 420),
  ('fentanyl', 'Fentanyl', 'drugIngredient', 'opioids_phenylpiperidine', false, '{}'::text[], 421),
  ('pethidine', 'Pethidine', 'drugIngredient', 'opioids_phenylpiperidine', false, array['meperidine', 'demerol'], 422),
  ('remifentanil', 'Remifentanil', 'drugIngredient', 'opioids_phenylpiperidine', false, '{}'::text[], 423),
  ('tramadol', 'Tramadol', 'drugIngredient', 'opioids', false, array['tramal'], 430),
  ('methadone', 'Methadone', 'drugIngredient', 'opioids', false, '{}'::text[], 431),
  ('buprenorphine', 'Buprenorphine', 'drugIngredient', 'opioids', false, '{}'::text[], 432),
  ('nalbuphine', 'Nalbuphine', 'drugIngredient', 'opioids', false, '{}'::text[], 433),
  ('local_anaesthetics', 'Local anaesthetics', 'drugClass', null, false, array['local anaesthetic', 'local anesthetic'], 500),
  ('local_anaesthetics_amide', 'Amide local anaesthetics', 'drugClass', 'local_anaesthetics', false, array['amide local anaesthetic', 'amide local anesthetic'], 510),
  ('lidocaine', 'Lidocaine', 'drugIngredient', 'local_anaesthetics_amide', false, array['lignocaine', 'xylocaine'], 511),
  ('bupivacaine', 'Bupivacaine', 'drugIngredient', 'local_anaesthetics_amide', false, array['marcaine'], 512),
  ('levobupivacaine', 'Levobupivacaine', 'drugIngredient', 'local_anaesthetics_amide', false, array['chirocaine'], 513),
  ('ropivacaine', 'Ropivacaine', 'drugIngredient', 'local_anaesthetics_amide', false, array['naropin'], 514),
  ('prilocaine', 'Prilocaine', 'drugIngredient', 'local_anaesthetics_amide', false, '{}'::text[], 515),
  ('local_anaesthetics_ester', 'Ester local anaesthetics', 'drugClass', 'local_anaesthetics', true, array['ester local anaesthetic', 'ester local anesthetic'], 520),
  ('procaine', 'Procaine', 'drugIngredient', 'local_anaesthetics_ester', false, '{}'::text[], 521),
  ('tetracaine', 'Tetracaine', 'drugIngredient', 'local_anaesthetics_ester', false, array['amethocaine'], 522),
  ('benzocaine', 'Benzocaine', 'drugIngredient', 'local_anaesthetics_ester', false, '{}'::text[], 523),
  ('neuromuscular_blockers', 'Neuromuscular blockers', 'drugClass', null, true, array['neuromuscular blocker', 'neuromuscular blocking', 'muscle relaxant', 'nmba', 'paralytic'], 600),
  ('suxamethonium', 'Suxamethonium', 'drugIngredient', 'neuromuscular_blockers', false, array['succinylcholine', 'scoline', 'sux'], 601),
  ('rocuronium', 'Rocuronium', 'drugIngredient', 'neuromuscular_blockers', false, array['esmeron'], 602),
  ('vecuronium', 'Vecuronium', 'drugIngredient', 'neuromuscular_blockers', false, '{}'::text[], 603),
  ('atracurium', 'Atracurium', 'drugIngredient', 'neuromuscular_blockers', false, '{}'::text[], 604),
  ('cisatracurium', 'Cisatracurium', 'drugIngredient', 'neuromuscular_blockers', false, array['nimbex'], 605),
  ('general_anaesthetics', 'IV anaesthetic agents', 'drugClass', null, false, '{}'::text[], 620),
  ('propofol', 'Propofol', 'drugIngredient', 'general_anaesthetics', false, array['diprivan'], 621),
  ('ketamine', 'Ketamine', 'drugIngredient', 'general_anaesthetics', false, array['ketalar'], 622),
  ('thiopental', 'Thiopental', 'drugIngredient', 'general_anaesthetics', false, array['thiopentone', 'pentothal'], 623),
  ('etomidate', 'Etomidate', 'drugIngredient', 'general_anaesthetics', false, '{}'::text[], 624),
  ('benzodiazepines', 'Benzodiazepines', 'drugClass', null, true, array['benzodiazepine', 'benzo'], 700),
  ('diazepam', 'Diazepam', 'drugIngredient', 'benzodiazepines', false, array['valium'], 701),
  ('midazolam', 'Midazolam', 'drugIngredient', 'benzodiazepines', false, array['hypnovel', 'dormicum'], 702),
  ('lorazepam', 'Lorazepam', 'drugIngredient', 'benzodiazepines', false, array['ativan'], 703),
  ('proton_pump_inhibitors', 'Proton pump inhibitors', 'drugClass', null, true, array['proton pump inhibitor', 'ppi'], 720),
  ('omeprazole', 'Omeprazole', 'drugIngredient', 'proton_pump_inhibitors', false, array['losec'], 721),
  ('pantoprazole', 'Pantoprazole', 'drugIngredient', 'proton_pump_inhibitors', false, '{}'::text[], 722),
  ('esomeprazole', 'Esomeprazole', 'drugIngredient', 'proton_pump_inhibitors', false, array['nexium'], 723),
  ('ondansetron', 'Ondansetron', 'drugIngredient', null, false, array['zofran'], 730),
  ('metoclopramide', 'Metoclopramide', 'drugIngredient', null, false, array['maxolon', 'plasil', 'reglan'], 735),
  ('heparins', 'Heparins', 'drugClass', null, true, array['low molecular weight heparin', 'lmwh'], 800),
  ('heparin', 'Heparin (unfractionated)', 'drugIngredient', 'heparins', false, array['unfractionated heparin', 'ufh'], 801),
  ('enoxaparin', 'Enoxaparin', 'drugIngredient', 'heparins', false, array['clexane', 'lovenox'], 802),
  ('tranexamic_acid', 'Tranexamic acid', 'drugIngredient', null, false, array['txa', 'cyklokapron', 'exacyl'], 810),
  ('corticosteroids', 'Corticosteroids', 'drugClass', null, false, array['corticosteroid', 'steroid'], 820),
  ('dexamethasone', 'Dexamethasone', 'drugIngredient', 'corticosteroids', false, array['decadron'], 821),
  ('hydrocortisone', 'Hydrocortisone', 'drugIngredient', 'corticosteroids', false, array['solu-cortef'], 822),
  ('prednisolone', 'Prednisolone', 'drugIngredient', 'corticosteroids', false, '{}'::text[], 823),
  ('methylprednisolone', 'Methylprednisolone', 'drugIngredient', 'corticosteroids', false, array['solu-medrol'], 824),
  ('sulfonamide_non_antibiotics', 'Non-antibiotic sulfonamides', 'drugClass', null, false, '{}'::text[], 830),
  ('furosemide', 'Furosemide', 'drugIngredient', 'sulfonamide_non_antibiotics', false, array['frusemide', 'lasix'], 831),
  ('insulins', 'Insulins', 'drugClass', null, false, array['insulin'], 840),
  ('insulin_human', 'Insulin (human soluble)', 'drugIngredient', 'insulins', false, array['soluble insulin', 'actrapid', 'regular insulin'], 841),
  ('oxytocin', 'Oxytocin', 'drugIngredient', null, false, array['syntocinon', 'pitocin'], 850),
  ('atropine', 'Atropine', 'drugIngredient', null, false, '{}'::text[], 860),
  ('adrenaline', 'Adrenaline', 'drugIngredient', null, false, array['epinephrine', 'epipen'], 861),
  ('noradrenaline', 'Noradrenaline', 'drugIngredient', null, false, array['norepinephrine', 'levophed'], 862),
  ('salbutamol', 'Salbutamol', 'drugIngredient', null, false, array['albuterol', 'ventolin'], 870),
  ('potassium_chloride', 'Potassium chloride', 'drugIngredient', null, false, array['kcl'], 880),
  ('magnesium_sulfate', 'Magnesium sulfate', 'drugIngredient', null, false, array['magnesium sulphate', 'mgso4'], 881),
  ('calcium_gluconate', 'Calcium gluconate', 'drugIngredient', null, false, '{}'::text[], 882),
  ('tetanus_immunoglobulin', 'Tetanus immunoglobulin', 'drugIngredient', null, false, array['anti-tetanus immunoglobulin', 'tig'], 890),
  ('vaccines', 'Vaccines', 'drugClass', null, false, array['vaccine'], 895),
  ('tetanus_toxoid', 'Tetanus toxoid vaccine', 'drugIngredient', 'vaccines', false, array['tetanus toxoid', 'tetanus vaccine', 'td vaccine', 'tt vaccine'], 896),
  ('iodinated_contrast', 'Iodinated contrast media', 'drugClass', null, false, array['contrast', 'iv contrast', 'contrast media', 'contrast dye', 'radiocontrast', 'iodinated contrast'], 900),
  ('gadolinium', 'Gadolinium contrast', 'drugIngredient', null, false, array['gadolinium'], 901),
  ('antiseptics', 'Antiseptics', 'drugClass', null, false, '{}'::text[], 910),
  ('chlorhexidine', 'Chlorhexidine', 'drugIngredient', 'antiseptics', false, array['hibiscrub', 'hibitane', 'chg'], 911),
  ('povidone_iodine', 'Povidone-iodine', 'drugIngredient', 'antiseptics', false, array['betadine', 'iodine', 'povidone'], 912),
  ('sulfites', 'Sulfites', 'excipient', null, false, array['sulphites', 'sulfite', 'sulphite', 'metabisulfite', 'metabisulphite'], 1000),
  ('polyethylene_glycol', 'Polyethylene glycol (PEG)', 'excipient', null, false, array['peg', 'macrogol'], 1001),
  ('gelatin', 'Gelatin', 'excipient', null, false, array['gelatine', 'gelofusine', 'haemaccel'], 1002),
  ('peanut', 'Peanut', 'food', null, false, array['groundnut'], 1100),
  ('tree_nuts', 'Tree nuts', 'food', null, false, array['nut', 'almond', 'cashew', 'walnut', 'hazelnut', 'pistachio'], 1101),
  ('crustacean_shellfish', 'Shellfish (crustacean)', 'food', null, false, array['shellfish', 'shrimp', 'prawn', 'crab', 'lobster'], 1102),
  ('fish', 'Fish', 'food', null, false, '{}'::text[], 1103),
  ('egg', 'Egg', 'food', null, false, '{}'::text[], 1104),
  ('milk', 'Milk', 'food', null, false, array['dairy', 'cow milk'], 1105),
  ('soy', 'Soy', 'food', null, false, array['soya', 'soybean'], 1106),
  ('wheat', 'Wheat', 'food', null, false, array['gluten'], 1107),
  ('sesame', 'Sesame', 'food', null, false, '{}'::text[], 1108),
  ('latex', 'Latex (natural rubber)', 'material', null, false, array['natural rubber', 'rubber'], 1200),
  ('adhesive_tape', 'Adhesive tape and plasters', 'material', null, false, array['adhesive', 'tape', 'plaster', 'elastoplast', 'micropore'], 1201),
  ('nickel', 'Nickel', 'material', null, false, '{}'::text[], 1202),
  ('pollen', 'Pollen', 'environmental', null, false, array['hay fever', 'hayfever', 'grass pollen'], 1300),
  ('dust_mite', 'House dust mite', 'environmental', null, false, array['dust mite', 'house dust', 'dust'], 1301),
  ('insect_venom', 'Insect stings (bee, wasp)', 'environmental', null, false, array['bee', 'wasp', 'bee sting', 'wasp sting', 'insect sting', 'hymenoptera'], 1302),
  ('animal_dander', 'Animal dander', 'environmental', null, false, array['dander', 'cat', 'dog'], 1303),
  ('mould', 'Mould', 'environmental', null, false, array['mold', 'mildew'], 1304)
on conflict (code) do nothing;

insert into public.allergen_cross_reactivity (from_code, to_code, risk, note)
values
  ('penicillins', 'cephalosporins', 'low', 'Cross-reactivity is about 1 to 2 percent, mostly through shared side chains.'),
  ('cephalosporins', 'penicillins', 'low', 'Cross-reactivity is about 1 to 2 percent, mostly through shared side chains.'),
  ('amoxicillin', 'cefalexin', 'moderate', 'Amoxicillin and cefalexin share an identical R1 side chain.'),
  ('ampicillin', 'cefalexin', 'moderate', 'Ampicillin and cefalexin share an identical R1 side chain.'),
  ('penicillins', 'carbapenems', 'low', 'Cross-reactivity with carbapenems is under 1 percent.'),
  ('cephalosporins', 'carbapenems', 'low', 'Cross-reactivity with carbapenems is under 1 percent.'),
  ('cephalosporins', 'cephalosporins', 'low', 'Cephalosporins cross-react mainly when they share a side chain.'),
  ('ceftazidime', 'aztreonam', 'moderate', 'Ceftazidime and aztreonam share an identical R1 side chain.'),
  ('aztreonam', 'ceftazidime', 'moderate', 'Ceftazidime and aztreonam share an identical R1 side chain.'),
  ('nsaids', 'coxibs', 'low', 'COX-2 inhibitors are usually tolerated in NSAID hypersensitivity, but not always.'),
  ('nsaids', 'pyrazolones', 'moderate', 'Metamizole commonly cross-reacts in NSAID hypersensitivity.'),
  ('opioids', 'opioids', 'low', 'True allergy across opioid groups is uncommon; many reactions are histamine release.'),
  ('local_anaesthetics_amide', 'local_anaesthetics_amide', 'low', 'Cross-reactivity between amide local anaesthetics is rare.'),
  ('corticosteroids', 'corticosteroids', 'low', 'Cross-reactivity between corticosteroids is uncommon.')
on conflict (from_code, to_code) do nothing;

insert into public.drug_product_allergens (drug_product_id, allergen_code)
select p.id, m.code
  from public.drug_products p
  join (values
    ('ceftriaxone', 'ceftriaxone'),
    ('cefazolin', 'cefazolin'),
    ('ampicillin', 'ampicillin'),
    ('benzylpenicillin', 'benzylpenicillin'),
    ('cloxacillin', 'cloxacillin'),
    ('gentamicin', 'gentamicin'),
    ('metronidazole', 'metronidazole'),
    ('amoxicillin', 'amoxicillin'),
    ('amoxicillin + clavulanic acid', 'amoxicillin'),
    ('amoxicillin + clavulanic acid', 'clavulanic_acid'),
    ('ciprofloxacin', 'ciprofloxacin'),
    ('doxycycline', 'doxycycline'),
    ('paracetamol', 'paracetamol'),
    ('ibuprofen', 'ibuprofen'),
    ('diclofenac', 'diclofenac'),
    ('tramadol', 'tramadol'),
    ('morphine', 'morphine'),
    ('ketamine', 'ketamine'),
    ('propofol', 'propofol'),
    ('suxamethonium', 'suxamethonium'),
    ('lidocaine 1%', 'lidocaine'),
    ('atropine', 'atropine'),
    ('adrenaline', 'adrenaline'),
    ('noradrenaline', 'noradrenaline'),
    ('diazepam', 'diazepam'),
    ('midazolam', 'midazolam'),
    ('omeprazole', 'omeprazole'),
    ('ondansetron', 'ondansetron'),
    ('metoclopramide', 'metoclopramide'),
    ('tranexamic acid', 'tranexamic_acid'),
    ('enoxaparin', 'enoxaparin'),
    ('heparin', 'heparin'),
    ('dexamethasone', 'dexamethasone'),
    ('hydrocortisone', 'hydrocortisone'),
    ('furosemide', 'furosemide'),
    ('insulin, soluble', 'insulin_human'),
    ('oxytocin', 'oxytocin'),
    ('potassium chloride concentrate', 'potassium_chloride'),
    ('magnesium sulfate', 'magnesium_sulfate'),
    ('calcium gluconate 10%', 'calcium_gluconate'),
    ('salbutamol', 'salbutamol'),
    ('tetanus immunoglobulin', 'tetanus_immunoglobulin')
  ) as m(generic, code) on lower(trim(p.generic_name)) = m.generic
on conflict do nothing;
notify pgrst, 'reload schema';
