-- An order saved by name is linked to its product, and a glucose hold is in
-- mg/dL (20261225100000, 20261225100001).
begin;
select plan(5);

create temp table enc as select tests.create_encounter(tests.create_patient()) as id;
create temp table o as select
  tests.create_med_order((select id from enc), 'Heparin Infusion', 'IV') as heparin,
  tests.create_med_order((select id from enc), 'Morphine', 'PO') as morphine,
  tests.create_med_order((select id from enc), 'Unknownium', 'IV') as unknown;

select is(
  (select p.generic_name from public.medication_orders m join public.drug_products p on p.id = m.drug_product_id
    where m.id = (select heparin from o)),
  'Heparin', '"Heparin Infusion" is the drug Heparin, so its high-alert witness applies');

select is(
  (select p.form::text from public.medication_orders m join public.drug_products p on p.id = m.drug_product_id
    where m.id = (select morphine from o)),
  'tablet', 'oral morphine is the tablet, not the injection');

select is(
  (select drug_product_id from public.medication_orders where id = (select unknown from o)),
  null, 'a drug not in the formulary is still prescribed by name');

select throws_ok(
  $$ select tests.create_med_order((select id from enc), 'Insulin', 'SC',
       '{"kind": "fixedInterval", "intervalHours": 8, "holdParameters": [{"vital": "glucose", "op": "<", "value": 4}]}') $$,
  'P0001', 'Blood glucose hold parameters are in mg/dL: 4 mmol/L is 72 mg/dL.',
  'a glucose hold in mmol/L is refused');

select lives_ok(
  $$ select tests.create_med_order((select id from enc), 'Insulin', 'SC',
       '{"kind": "fixedInterval", "intervalHours": 8, "holdParameters": [{"vital": "glucose", "op": "<", "value": 72}]}') $$,
  'one in mg/dL is kept');

select * from finish();
rollback;
