-- =============================================================================
-- The formulary is drugs, and each drug has its products
-- =============================================================================
-- drug_products (20260911234000) is one row per product: Paracetamol 500 mg
-- tablet and Paracetamol 1 g/100 mL infusion are two rows that share nothing
-- but the spelling of their generic name. What belongs to the medicine and
-- not to a box - its class, its 24-hour ceiling, what it is for and when not
-- to give it - had nowhere to live, so the ceiling was kept twice
-- (4000 mg on the tablet, 4 g on the infusion) and nothing could add the two
-- together.
--
--   - drugs: one row per medicine. Its name, therapeutic class, the 24-hour
--     ceiling across every form (max_daily_dose in max_daily_dose_unit), and
--     the reference text a pharmacist keeps for it: indications, dosing,
--     contraindications, cautions (renal, hepatic, pregnancy) and
--     interactions. history diverts to audit_events like the other master
--     data. Read by any active user, written with configure_facility.
--   - drug_products.drug_id: the product's drug, required. The product keeps
--     its form, strength, routes, dispensing unit, pack, storage and the
--     controlled and high-alert flags: concentrated potassium chloride is
--     high alert, the oral solution is not.
--   - drug_products.generic_name and therapeutic_class stay, kept equal to
--     the drug's by drug_products_link_drug and drugs_cascade_to_products,
--     because orders, the prescribing form and older clients read them. A
--     product saved without a drug_id (an older client) is linked to the drug
--     of that name, which is made if there is none.
--   - drug_products.max_daily_dose stays for older clients; the app now takes
--     the drug's ceiling first.
--
-- The backfill makes a drug of each distinct generic name, its class and
-- ceiling from its first product (by sort order) that has one, and renames
-- the two seeded names that carried a strength: "Lidocaine 1%" and "Calcium
-- gluconate 10%" are Lidocaine and Calcium gluconate, unless a drug of that
-- name already exists. Their strengths already say 10 mg/mL and 100 mg/mL.
--
-- DATABASE IMPACT
--   drugs                      new table, RLS, realtime, audit trigger
--   drug_products.drug_id      new uuid FK, not null after backfill, indexed
--   drug_products              two triggers; generic_name and
--                              therapeutic_class follow the drug
--   data                       one drug per generic name (tens of rows);
--                              two products renamed
--   medication_orders          unchanged: an order names its product, and the
--                              product names its drug
--   breaking                   none: an older client's insert is linked by
--                              name; its edit of generic_name is put back to
--                              the drug's

create table if not exists public.drugs (
  id                  uuid primary key default gen_random_uuid(),
  name                text not null,
  therapeutic_class   text not null default 'other',
  max_daily_dose      numeric,
  max_daily_dose_unit text,
  indications         text,
  dosing              text,
  contraindications   text,
  cautions            text,
  interactions        text,
  created_at          timestamptz not null default now(),
  history             jsonb not null default '[]'::jsonb,
  constraint drugs_name_check check (length(trim(name)) > 0),
  -- TherapeuticClass.name in Dart; test/formulary_drugs_parity_test.dart
  -- holds the list to the enum.
  constraint drugs_therapeutic_class_check check (therapeutic_class in (
    'antibiotic', 'analgesic', 'antipyretic', 'antiInflammatory',
    'anticoagulant', 'antiplatelet', 'antiviral', 'antifungal',
    'antiparasitic', 'cardiovascular', 'respiratory', 'gastrointestinal',
    'endocrine', 'cnsActive', 'anaesthetic', 'fluidElectrolyte', 'other'
  )),
  -- A ceiling is an amount in a dose unit (DrugFormulary.doseUnits), or
  -- nothing at all. Spelled out with "is not null": a null inside a check
  -- passes it, so "4 in no unit" would otherwise be saved.
  constraint drugs_max_daily_dose_check check (
    (max_daily_dose is null and max_daily_dose_unit is null)
    or (max_daily_dose is not null and max_daily_dose > 0
        and max_daily_dose_unit is not null
        and max_daily_dose_unit in ('mg', 'g', 'mcg', 'mL', 'units', 'tablets', 'puffs', 'drops'))
  )
);

create unique index if not exists drugs_name_uidx on public.drugs (lower(trim(name)));

comment on table public.drugs is
  'The medicines in the formulary: what is true of a drug whatever its form. Its products are drug_products.';
comment on column public.drugs.max_daily_dose is
  'The 24-hour ceiling across every form of the drug, in max_daily_dose_unit; advice, not enforcement.';

alter table public.drugs enable row level security;

drop policy if exists drugs_select on public.drugs;
create policy drugs_select on public.drugs
  for select using (public.is_active_user());

drop policy if exists drugs_write on public.drugs;
create policy drugs_write on public.drugs for all
  using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

drop trigger if exists drugs_divert_history on public.drugs;
create trigger drugs_divert_history
  before insert or update on public.drugs
  for each row execute function public.divert_history_to_audit();

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'drugs'
  ) then
    alter publication supabase_realtime add table public.drugs;
  end if;
exception when undefined_object then
  raise notice 'No supabase_realtime publication; drugs is not streamed.';
end $$;

-- ---------------------------------------------------------------------------
-- Backfill: a drug for each generic name, and each product linked to it.
-- ---------------------------------------------------------------------------
insert into public.drugs (name, therapeutic_class, max_daily_dose, max_daily_dose_unit)
select distinct on (lower(trim(p.generic_name)))
       trim(p.generic_name),
       p.therapeutic_class,
       p.max_daily_dose,
       case when p.max_daily_dose is null then null else p.dose_unit end
  from public.drug_products p
 order by lower(trim(p.generic_name)), (p.max_daily_dose is null), p.sort_order, p.created_at
on conflict do nothing;

alter table public.drug_products
  add column if not exists drug_id uuid references public.drugs (id);

update public.drug_products p
   set drug_id = d.id
  from public.drugs d
 where p.drug_id is null
   and lower(trim(d.name)) = lower(trim(p.generic_name));

alter table public.drug_products alter column drug_id set not null;

create index if not exists drug_products_drug_id_idx on public.drug_products (drug_id);

comment on column public.drug_products.drug_id is
  'The drug this product is a form of. generic_name and therapeutic_class follow it.';

-- ---------------------------------------------------------------------------
-- A product's name and class are its drug's.
-- ---------------------------------------------------------------------------
create or replace function public.drug_products_link_drug()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  d public.drugs;
begin
  if new.drug_id is null then
    -- An older client, which knows only the name.
    select * into d from public.drugs where lower(trim(name)) = lower(trim(new.generic_name));
    if not found then
      insert into public.drugs (name, therapeutic_class)
      values (trim(new.generic_name), coalesce(new.therapeutic_class, 'other'))
      returning * into d;
    end if;
    new.drug_id := d.id;
  else
    select * into d from public.drugs where id = new.drug_id;
    if not found then
      raise exception 'Drug % is not in the formulary.', new.drug_id using errcode = '23503';
    end if;
  end if;
  new.generic_name := d.name;
  new.therapeutic_class := d.therapeutic_class;
  return new;
end;
$$;

comment on function public.drug_products_link_drug() is
  'Before insert or update on drug_products: links a product saved by name to its drug (making one if '
  'needed), and keeps generic_name and therapeutic_class equal to the drug''s.';

revoke execute on function public.drug_products_link_drug() from public, anon;

drop trigger if exists drug_products_link_drug on public.drug_products;
create trigger drug_products_link_drug
  before insert or update on public.drug_products
  for each row execute function public.drug_products_link_drug();

create or replace function public.drugs_cascade_to_products()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  update public.drug_products
     set generic_name = new.name,
         therapeutic_class = new.therapeutic_class
   where drug_id = new.id
     and (generic_name is distinct from new.name
          or therapeutic_class is distinct from new.therapeutic_class);
  return null;
end;
$$;

comment on function public.drugs_cascade_to_products() is
  'After a drug is renamed or reclassed: its products'' generic_name and therapeutic_class follow.';

revoke execute on function public.drugs_cascade_to_products() from public, anon;

drop trigger if exists drugs_cascade_to_products on public.drugs;
create trigger drugs_cascade_to_products
  after update of name, therapeutic_class on public.drugs
  for each row execute function public.drugs_cascade_to_products();

-- ---------------------------------------------------------------------------
-- The two seeded names that carried a strength.
-- ---------------------------------------------------------------------------
update public.drugs d
   set name = m.clean
  from (values ('lidocaine 1%', 'Lidocaine'), ('calcium gluconate 10%', 'Calcium gluconate')) as m(raw, clean)
 where lower(trim(d.name)) = m.raw
   and not exists (select 1 from public.drugs o where lower(trim(o.name)) = lower(m.clean));
