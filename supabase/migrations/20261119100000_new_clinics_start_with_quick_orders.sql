-- A new outpatient clinic starts with the default quick orders.
--
-- 20261118100000 seeded the fourteen quick orders the app used to carry into
-- the clinics that existed then. A clinic created afterwards started with
-- none, and the main database had no clinics yet, so no clinic there would
-- ever have had them without an administrator typing all fourteen.
--
-- The list lives once, in opd_default_quick_orders(). A trigger gives it to
-- a clinic inserted with an empty list. A trigger rather than a column
-- default, because the app always sends quick_orders on insert, empty or
-- not. An administrator who later empties a clinic's list keeps it empty:
-- only inserts are seeded.
--
-- The app's mock database carries the same list
-- (OpdQuickOrder.defaultsJson); test/opd_quick_order_test.dart holds the
-- two to each other.

create or replace function public.opd_default_quick_orders()
returns jsonb
language sql
immutable
set search_path = public
as $fn$
  select $seed$[
      {"id": "amoxicillin-500", "kind": "medication", "group": "Antibiotics",
       "label": "Amoxicillin 500 mg", "detail": "PO TDS × 5 days (15 caps)",
       "drug": "Amoxicillin", "dose": "500 mg", "route": "PO", "frequency": "TID", "duration": "5 days"},
      {"id": "ciprofloxacin-500", "kind": "medication", "group": "Antibiotics",
       "label": "Ciprofloxacin 500 mg", "detail": "PO BD × 5 days (10 tabs)",
       "drug": "Ciprofloxacin", "dose": "500 mg", "route": "PO", "frequency": "BID", "duration": "5 days",
       "cautions": ["notInPregnancy"]},
      {"id": "doxycycline-100", "kind": "medication", "group": "Antibiotics",
       "label": "Doxycycline 100 mg", "detail": "PO BD × 7 days (14 caps)",
       "drug": "Doxycycline", "dose": "100 mg", "route": "PO", "frequency": "BID", "duration": "7 days",
       "cautions": ["notInPregnancy"]},
      {"id": "paracetamol-1000", "kind": "medication", "group": "Analgesics",
       "label": "Paracetamol 1000 mg", "detail": "PO QDS PRN × 5 days (20 tabs)",
       "drug": "Paracetamol"},
      {"id": "ibuprofen-400", "kind": "medication", "group": "Analgesics",
       "label": "Ibuprofen 400 mg", "detail": "PO TDS with food × 5 days (15 tabs)",
       "drug": "Ibuprofen", "dose": "400 mg", "route": "PO", "frequency": "TID", "duration": "5 days"},
      {"id": "omeprazole-20", "kind": "medication", "group": "GI",
       "label": "Omeprazole 20 mg", "detail": "PO OD before breakfast × 14 days",
       "drug": "Omeprazole", "dose": "20 mg", "route": "PO", "frequency": "QD", "duration": "14 days"},
      {"id": "ors", "kind": "medication", "group": "GI",
       "label": "Oral Rehydration Salts (ORS)", "detail": "1 sachet in 1 L water PO PRN (4 pkts)",
       "drug": "Oral rehydration salts", "dose": "1 sachet", "route": "PO", "frequency": "AD LIB",
       "indication": "After each loose stool"},
      {"id": "ferrous-folic", "kind": "medication", "group": "Supplements",
       "label": "Ferrous Sulfate + Folic Acid", "detail": "200 mg/0.4 mg PO OD × 30 days",
       "drug": "Ferrous sulfate + folic acid", "dose": "1 tablet", "route": "PO", "frequency": "QD", "duration": "30 days"},
      {"id": "multivitamins", "kind": "medication", "group": "Supplements",
       "label": "Multivitamins Tablet", "detail": "PO OD × 30 days (30 tabs)",
       "drug": "Multivitamins", "dose": "1 tablet", "route": "PO", "frequency": "QD", "duration": "30 days"},
      {"id": "cbc", "kind": "laboratory", "group": "Labs",
       "label": "Complete Blood Count (CBC)", "detail": "Haematology routine work-up",
       "tests": ["Complete Blood Count (CBC)"]},
      {"id": "urinalysis", "kind": "laboratory", "group": "Labs",
       "label": "Urinalysis (Dipstick)", "detail": "Routine urine screening",
       "tests": ["Urinalysis (Dipstick)"]},
      {"id": "malaria-rdt", "kind": "laboratory", "group": "Labs",
       "label": "Malaria RDT", "detail": "Rapid antigen test",
       "tests": ["Malaria Rapid Diagnostic Test"]},
      {"id": "cxr-pa", "kind": "radiology", "group": "Imaging",
       "label": "Chest X-Ray (PA view)", "detail": "Outpatient diagnostic radiology",
       "modality": "X-Ray", "bodySite": "Chest (PA view)"},
      {"id": "pelvic-us", "kind": "radiology", "group": "Imaging",
       "label": "Pelvic / Obstetric US", "detail": "Outpatient ultrasound evaluation",
       "modality": "Ultrasound", "bodySite": "Pelvis / obstetric"}
    ]$seed$::jsonb
$fn$;

comment on function public.opd_default_quick_orders() is
  'The quick orders a new outpatient clinic starts with.';

revoke execute on function public.opd_default_quick_orders() from public, anon;
grant execute on function public.opd_default_quick_orders() to authenticated;

create or replace function public.seed_clinic_quick_orders()
returns trigger
language plpgsql
set search_path = public
as $fn$
begin
  if new.quick_orders is null or new.quick_orders = '[]'::jsonb then
    new.quick_orders := public.opd_default_quick_orders();
  end if;
  return new;
end;
$fn$;

comment on function public.seed_clinic_quick_orders() is
  'Gives an outpatient clinic inserted without quick orders the default list.';

revoke execute on function public.seed_clinic_quick_orders() from public, anon;

drop trigger if exists outpatient_clinics_seed_quick_orders on public.outpatient_clinics;
create trigger outpatient_clinics_seed_quick_orders
  before insert on public.outpatient_clinics
  for each row execute function public.seed_clinic_quick_orders();
