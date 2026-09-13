-- An order picked from the drug formulary is named by the generic name
-- ("Metronidazole"), not the product label ("Metronidazole 500 mg/100 mL
-- infusion"). The product's strength and form are kept here, beside the
-- name, as they were when prescribed: a later formulary edit doesn't change
-- what the order says. Orders from before this column keep their label as
-- their name and have no formulation.

alter table public.medication_orders
  add column if not exists formulation text;

comment on column public.medication_orders.formulation is
  'The formulary product''s strength and form as prescribed, e.g. ''500 mg/100 mL infusion''; null for a drug prescribed by name.';
