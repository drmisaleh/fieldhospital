-- Migration: 20260911234000_drug_products.sql
-- Description: The drug formulary as master data, and a link to it from
-- every medication order (docs/pharmacy-portal-design.md, phase 0).
--
-- Until now a prescription named its drug in free text: medication_orders
-- has medication_id and medication_name, and the form writes the typed name
-- into both. A pharmacy cannot verify, dispense or count stock against a
-- string, so the pharmacy portal starts here:
--   - drug_products: one row per product the hospital stocks (generic name,
--     form, strength), with the unit it is prescribed in, the routes it may
--     be given by (the first is the default), the unit it is dispensed in,
--     and the controlled-drug and high-alert flags;
--   - max_daily_dose is a 24-hour ceiling in dose_unit, prefilled into a PRN
--     order's cumulative limit; it is advice, not enforcement;
--   - is_active rather than deletion, so orders that named an archived
--     product still resolve it; sort_order for the order it is listed in;
--   - history, a write-only inbox diverted to audit_events like the other
--     master data (divert_history_to_audit, 20260904210000);
--   - read by any active user, written with configure_facility, as
--     fluid_products is (20260911180000).
-- medication_orders.drug_product_id is nullable: a drug not in the formulary
-- is still prescribed by name, and older orders keep their text. Regimen
-- changes copy it forward on their own, because
-- modify_medication_order_atomic builds the successor with
-- jsonb_populate_record over the whole row.
--
-- The seed is a starter list drawn from the WHO essential medicines list and
-- the drugs a field surgical hospital commonly stocks. A pharmacist should
-- review it against local stock before go-live; every row is editable in
-- Settings.

create table if not exists public.drug_products (
  id               uuid primary key default gen_random_uuid(),
  code             text,
  generic_name     text not null,
  brand_name       text,
  form             text not null,
  strength         text not null,
  dose_unit        text not null,
  routes           text[] not null default '{}',
  dispensing_unit  text not null,
  pack_size        int,
  is_controlled    boolean not null default false,
  is_high_alert    boolean not null default false,
  storage          text,
  max_daily_dose   numeric,
  is_active        boolean not null default true,
  sort_order       int not null default 0,
  created_at       timestamptz not null default now(),
  history          jsonb not null default '[]'::jsonb,
  constraint drug_products_generic_name_check check (length(trim(generic_name)) > 0),
  constraint drug_products_strength_check check (length(trim(strength)) > 0),
  constraint drug_products_dispensing_unit_check check (length(trim(dispensing_unit)) > 0),
  constraint drug_products_form_check
    check (form in ('tablet', 'capsule', 'oralLiquid', 'injection', 'infusion', 'suppository',
                    'topical', 'eyeDrops', 'inhaler', 'other')),
  -- The prescribing form's dose units and routes (DrugFormulary.doseUnits
  -- and DrugFormulary.routes in Dart). A product the form could not
  -- prescribe is refused here rather than silently mis-prefilled.
  constraint drug_products_dose_unit_check
    check (dose_unit in ('mg', 'g', 'mcg', 'mL', 'units', 'tablets', 'puffs', 'drops')),
  constraint drug_products_routes_check
    check (cardinality(routes) > 0
           and routes <@ array['IV', 'PO', 'IM', 'SC', 'Sublingual', 'Inhalation', 'Topical', 'PR']::text[]),
  constraint drug_products_storage_check
    check (storage is null or storage in ('room', 'fridge', 'frozen', 'locked')),
  constraint drug_products_pack_size_check check (pack_size is null or pack_size > 0),
  constraint drug_products_max_daily_dose_check check (max_daily_dose is null or max_daily_dose > 0)
);

-- A product is its generic name, form and strength; the same drug in a
-- second strength is a second product.
create unique index if not exists drug_products_identity_uidx
  on public.drug_products (lower(trim(generic_name)), form, lower(trim(strength)));

comment on table public.drug_products is
  'The drug formulary: the products offered when prescribing, and what the pharmacy verifies and dispenses against.';

alter table public.drug_products enable row level security;

drop policy if exists drug_products_select on public.drug_products;
create policy drug_products_select on public.drug_products
  for select using (public.is_active_user());

drop policy if exists drug_products_write on public.drug_products;
create policy drug_products_write on public.drug_products for all
  using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

drop trigger if exists drug_products_divert_history on public.drug_products;
create trigger drug_products_divert_history
  before insert or update on public.drug_products
  for each row execute function public.divert_history_to_audit();

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'drug_products'
  ) then
    alter publication supabase_realtime add table public.drug_products;
  end if;
exception when undefined_object then
  raise notice 'No supabase_realtime publication; drug_products is not streamed.';
end $$;

alter table public.medication_orders
  add column if not exists drug_product_id uuid references public.drug_products (id);

create index if not exists medication_orders_drug_product_id_idx
  on public.medication_orders (drug_product_id)
  where drug_product_id is not null;

comment on column public.medication_orders.drug_product_id is
  'The formulary product prescribed, when it was picked from the formulary; null for a drug prescribed by name.';

insert into public.drug_products
  (generic_name, form, strength, dose_unit, routes, dispensing_unit,
   is_controlled, is_high_alert, storage, max_daily_dose, sort_order)
values
  -- Antibiotics
  ('Ceftriaxone', 'injection', '1 g', 'g', array['IV', 'IM'], 'vial', false, false, 'room', null, 10),
  ('Cefazolin', 'injection', '1 g', 'g', array['IV'], 'vial', false, false, 'room', null, 20),
  ('Ampicillin', 'injection', '1 g', 'g', array['IV', 'IM'], 'vial', false, false, 'room', null, 30),
  ('Benzylpenicillin', 'injection', '600 mg (1 MU)', 'mg', array['IV', 'IM'], 'vial', false, false, 'room', null, 40),
  ('Cloxacillin', 'injection', '500 mg', 'mg', array['IV'], 'vial', false, false, 'room', null, 50),
  ('Cloxacillin', 'capsule', '500 mg', 'mg', array['PO'], 'capsule', false, false, 'room', null, 60),
  ('Gentamicin', 'injection', '40 mg/mL (2 mL)', 'mg', array['IV', 'IM'], 'ampoule', false, false, 'room', null, 70),
  ('Metronidazole', 'infusion', '500 mg/100 mL', 'mg', array['IV'], 'bottle', false, false, 'room', null, 80),
  ('Metronidazole', 'tablet', '500 mg', 'mg', array['PO'], 'tablet', false, false, 'room', null, 90),
  ('Amoxicillin', 'capsule', '500 mg', 'mg', array['PO'], 'capsule', false, false, 'room', null, 100),
  ('Amoxicillin + clavulanic acid', 'tablet', '500 mg + 125 mg', 'mg', array['PO'], 'tablet', false, false, 'room', null, 110),
  ('Ciprofloxacin', 'tablet', '500 mg', 'mg', array['PO'], 'tablet', false, false, 'room', null, 120),
  ('Doxycycline', 'tablet', '100 mg', 'mg', array['PO'], 'tablet', false, false, 'room', null, 130),
  -- Analgesia
  ('Paracetamol', 'tablet', '500 mg', 'mg', array['PO'], 'tablet', false, false, 'room', 4000, 200),
  ('Paracetamol', 'infusion', '1 g/100 mL', 'g', array['IV'], 'bottle', false, false, 'room', 4, 210),
  ('Ibuprofen', 'tablet', '400 mg', 'mg', array['PO'], 'tablet', false, false, 'room', null, 220),
  ('Diclofenac', 'injection', '25 mg/mL (3 mL)', 'mg', array['IM'], 'ampoule', false, false, 'room', null, 230),
  ('Tramadol', 'capsule', '50 mg', 'mg', array['PO'], 'capsule', true, false, 'locked', null, 240),
  ('Morphine', 'injection', '10 mg/mL (1 mL)', 'mg', array['IV', 'IM', 'SC'], 'ampoule', true, true, 'locked', null, 250),
  ('Morphine', 'tablet', '10 mg', 'mg', array['PO'], 'tablet', true, true, 'locked', null, 260),
  ('Ketamine', 'injection', '50 mg/mL (10 mL)', 'mg', array['IV', 'IM'], 'vial', true, true, 'locked', null, 270),
  -- Anaesthesia and resuscitation
  ('Propofol', 'injection', '10 mg/mL (20 mL)', 'mg', array['IV'], 'ampoule', false, true, 'room', null, 300),
  ('Suxamethonium', 'injection', '50 mg/mL (2 mL)', 'mg', array['IV'], 'ampoule', false, true, 'fridge', null, 310),
  ('Lidocaine 1%', 'injection', '10 mg/mL (20 mL)', 'mg', array['SC'], 'vial', false, false, 'room', null, 320),
  ('Atropine', 'injection', '1 mg/mL (1 mL)', 'mg', array['IV', 'IM', 'SC'], 'ampoule', false, false, 'room', null, 330),
  ('Adrenaline', 'injection', '1 mg/mL (1 mL)', 'mg', array['IV', 'IM', 'SC'], 'ampoule', false, true, 'room', null, 340),
  ('Noradrenaline', 'injection', '1 mg/mL (4 mL)', 'mg', array['IV'], 'ampoule', false, true, 'room', null, 350),
  ('Diazepam', 'injection', '5 mg/mL (2 mL)', 'mg', array['IV'], 'ampoule', true, false, 'locked', null, 360),
  ('Diazepam', 'tablet', '5 mg', 'mg', array['PO'], 'tablet', true, false, 'locked', null, 370),
  ('Midazolam', 'injection', '5 mg/mL (1 mL)', 'mg', array['IV', 'IM'], 'ampoule', true, true, 'locked', null, 380),
  -- Gastrointestinal
  ('Omeprazole', 'injection', '40 mg', 'mg', array['IV'], 'vial', false, false, 'room', null, 400),
  ('Omeprazole', 'capsule', '20 mg', 'mg', array['PO'], 'capsule', false, false, 'room', null, 410),
  ('Ondansetron', 'injection', '2 mg/mL (2 mL)', 'mg', array['IV'], 'ampoule', false, false, 'room', null, 420),
  ('Metoclopramide', 'injection', '5 mg/mL (2 mL)', 'mg', array['IV', 'IM'], 'ampoule', false, false, 'room', null, 430),
  -- Haemostasis and anticoagulation
  ('Tranexamic acid', 'injection', '100 mg/mL (10 mL)', 'g', array['IV'], 'ampoule', false, false, 'room', null, 500),
  ('Enoxaparin', 'injection', '40 mg/0.4 mL', 'mg', array['SC'], 'prefilled syringe', false, true, 'room', null, 510),
  ('Heparin', 'injection', '5000 units/mL (5 mL)', 'units', array['IV', 'SC'], 'vial', false, true, 'room', null, 520),
  -- Steroids, diuretics, endocrine
  ('Dexamethasone', 'injection', '4 mg/mL (1 mL)', 'mg', array['IV', 'IM'], 'ampoule', false, false, 'room', null, 600),
  ('Hydrocortisone', 'injection', '100 mg', 'mg', array['IV', 'IM'], 'vial', false, false, 'room', null, 610),
  ('Furosemide', 'injection', '10 mg/mL (2 mL)', 'mg', array['IV', 'IM'], 'ampoule', false, false, 'room', null, 620),
  ('Furosemide', 'tablet', '40 mg', 'mg', array['PO'], 'tablet', false, false, 'room', null, 630),
  ('Insulin, soluble', 'injection', '100 units/mL (10 mL)', 'units', array['SC', 'IV'], 'vial', false, true, 'fridge', null, 640),
  ('Oxytocin', 'injection', '10 units/mL (1 mL)', 'units', array['IV', 'IM'], 'ampoule', false, true, 'fridge', null, 650),
  -- Electrolytes
  ('Potassium chloride concentrate', 'injection', '2 mmol/mL (10 mL)', 'mL', array['IV'], 'ampoule', false, true, 'locked', null, 700),
  ('Magnesium sulfate', 'injection', '500 mg/mL (10 mL)', 'g', array['IV', 'IM'], 'ampoule', false, true, 'room', null, 710),
  ('Calcium gluconate 10%', 'injection', '100 mg/mL (10 mL)', 'mL', array['IV'], 'ampoule', false, false, 'room', null, 720),
  -- Respiratory and immunisation
  ('Salbutamol', 'inhaler', '100 mcg/dose', 'puffs', array['Inhalation'], 'inhaler', false, false, 'room', null, 800),
  ('Tetanus immunoglobulin', 'injection', '250 units', 'units', array['IM'], 'vial', false, false, 'fridge', null, 810)
on conflict do nothing;
