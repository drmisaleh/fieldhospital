-- =============================================================================
-- drug_products gets the therapeutic_class the app already writes
-- =============================================================================
-- 24ed8de gave DrugProduct a therapeutic class (TherapeuticClass in
-- lib/data/models/drug_product.dart) and a dropdown for it in Settings, and
-- DrugProduct.toMap sends it as therapeutic_class on every insert and update.
-- No migration made the column, so PostgREST refused the unknown key and no
-- formulary product could be added or edited against a real database.
--
-- The values are TherapeuticClass.name; test/drug_product_therapeutic_class_
-- parity_test.dart holds the check list to the enum. Existing rows are
-- classed by generic name: the seed from 20260911234000, and anything added
-- since keeps 'other' until a pharmacist sets it.
--
-- DATABASE IMPACT: one column with a default, one backfill update over the
-- formulary (tens of rows). No lock of note.

alter table public.drug_products
  add column if not exists therapeutic_class text not null default 'other';

alter table public.drug_products
  drop constraint if exists drug_products_therapeutic_class_check;
alter table public.drug_products
  add constraint drug_products_therapeutic_class_check check (therapeutic_class in (
    'antibiotic', 'analgesic', 'antipyretic', 'antiInflammatory',
    'anticoagulant', 'antiplatelet', 'antiviral', 'antifungal',
    'antiparasitic', 'cardiovascular', 'respiratory', 'gastrointestinal',
    'endocrine', 'cnsActive', 'anaesthetic', 'fluidElectrolyte', 'other'
  ));

comment on column public.drug_products.therapeutic_class is
  'Broad therapeutic class for grouping and search (TherapeuticClass.name). Not an allergy class: allergen tagging is separate.';

update public.drug_products p
   set therapeutic_class = m.cls
  from (values
    ('ceftriaxone', 'antibiotic'),
    ('cefazolin', 'antibiotic'),
    ('ampicillin', 'antibiotic'),
    ('benzylpenicillin', 'antibiotic'),
    ('cloxacillin', 'antibiotic'),
    ('gentamicin', 'antibiotic'),
    ('metronidazole', 'antibiotic'),
    ('amoxicillin', 'antibiotic'),
    ('amoxicillin + clavulanic acid', 'antibiotic'),
    ('ciprofloxacin', 'antibiotic'),
    ('doxycycline', 'antibiotic'),
    ('paracetamol', 'analgesic'),
    ('ibuprofen', 'antiInflammatory'),
    ('diclofenac', 'antiInflammatory'),
    ('tramadol', 'analgesic'),
    ('morphine', 'analgesic'),
    ('ketamine', 'anaesthetic'),
    ('propofol', 'anaesthetic'),
    ('suxamethonium', 'anaesthetic'),
    ('lidocaine 1%', 'anaesthetic'),
    ('atropine', 'cardiovascular'),
    ('adrenaline', 'cardiovascular'),
    ('noradrenaline', 'cardiovascular'),
    ('diazepam', 'cnsActive'),
    ('midazolam', 'cnsActive'),
    ('omeprazole', 'gastrointestinal'),
    ('ondansetron', 'gastrointestinal'),
    ('metoclopramide', 'gastrointestinal'),
    ('tranexamic acid', 'other'),
    ('enoxaparin', 'anticoagulant'),
    ('heparin', 'anticoagulant'),
    ('dexamethasone', 'endocrine'),
    ('hydrocortisone', 'endocrine'),
    ('furosemide', 'cardiovascular'),
    ('insulin, soluble', 'endocrine'),
    ('oxytocin', 'endocrine'),
    ('potassium chloride concentrate', 'fluidElectrolyte'),
    ('magnesium sulfate', 'fluidElectrolyte'),
    ('calcium gluconate 10%', 'fluidElectrolyte'),
    ('salbutamol', 'respiratory'),
    ('tetanus immunoglobulin', 'other')
  ) as m(generic, cls)
 where lower(trim(p.generic_name)) = m.generic
   and p.therapeutic_class = 'other';

notify pgrst, 'reload schema';
