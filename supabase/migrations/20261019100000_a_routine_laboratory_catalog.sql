-- Migration: 20261019100000_a_routine_laboratory_catalog.sql
-- Description: The catalog offers the routine tests a field hospital runs.
--
-- The catalog shipped with five tests: a CBC without a differential, four
-- electrolytes, a random glucose, and two send-outs. Everything else a
-- clinician wanted had to be typed as a free-text order, which the lab
-- form then could not match to a component, so no range, no flag, and
-- nothing on the flowsheet.
--
--   - Tests are inserted with `on conflict do nothing` on their code and
--     components on (test, code), so a facility that has already edited a
--     seeded test keeps its edits; only what is missing is added. The CBC
--     gains its differential this way.
--   - Categories follow LabTestCategories in lab_models.dart; the ordering
--     form and the flowsheet group by the same names.
--   - Units are the ones the existing seed already used: mmol/L for
--     electrolytes, mg/dL for glucose, urea, creatinine and bilirubin,
--     U/L for enzymes. Reference ranges are adult values and are the
--     laboratory's to adjust (manage_lab_catalog).
--   - Qualitative results (a rapid test, a dipstick field) are components
--     with result_type 'select' and their options listed, so a technician
--     picks rather than types. The lab form today still offers a text
--     field for them; the value it stores is one of the options.
--   - Where the site laboratory usually cannot run a test (thyroid,
--     GeneXpert, drug levels) it is seeded as a send-out with a generic
--     destination the laboratory renames.
--
-- The two helpers below are dropped at the end.

create or replace function public.lab_seed_test(
  p_code text, p_name text, p_category text, p_subcategory text,
  p_specimen text, p_location public.lab_processing_type, p_tat int, p_sort int,
  p_instructions text default null, p_facility text default null
) returns void language plpgsql as $$
begin
  insert into public.lab_tests (
    code, name, category, subcategory, specimen_type, is_active,
    processing_location, send_out_facility, turnaround_hours, is_panel,
    sort_order, instructions
  ) values (
    p_code, p_name, p_category, p_subcategory, p_specimen, true,
    p_location, p_facility, p_tat, false, p_sort, p_instructions
  ) on conflict (code) do nothing;
end $$;

create or replace function public.lab_seed_component(
  p_test text, p_code text, p_name text, p_unit text default null,
  p_low numeric default null, p_high numeric default null,
  p_clow numeric default null, p_chigh numeric default null,
  p_dp int default 1, p_sort int default 0,
  p_type text default 'numeric', p_options text[] default null, p_text text default null,
  p_mlow numeric default null, p_mhigh numeric default null,
  p_flow numeric default null, p_fhigh numeric default null
) returns void language plpgsql as $$
begin
  insert into public.lab_test_components (
    lab_test_id, code, name, unit, ref_range_low, ref_range_high, ref_range_text,
    ref_male_low, ref_male_high, ref_female_low, ref_female_high,
    critical_low, critical_high, result_type, options, decimal_places, sort_order
  )
  select id, p_code, p_name, p_unit, p_low, p_high, p_text,
         p_mlow, p_mhigh, p_flow, p_fhigh,
         p_clow, p_chigh, p_type, p_options, p_dp, p_sort
    from public.lab_tests where code = p_test
  on conflict (lab_test_id, code) do nothing;
end $$;

-- ---------------------------------------------------------------------------
-- The five tests already seeded take their place in the new ordering.
-- ---------------------------------------------------------------------------
update public.lab_tests set sort_order = 100  where code = 'CBC'       and sort_order = 10;
update public.lab_tests set sort_order = 400  where code = 'LYTES'     and sort_order = 20;
update public.lab_tests set sort_order = 300  where code = 'GLUC'      and sort_order = 30;
update public.lab_tests set sort_order = 900  where code = 'BCX_EXT'   and sort_order = 40;
update public.lab_tests set sort_order = 1400 where code = 'HISTO_EXT' and sort_order = 50;

-- ---------------------------------------------------------------------------
-- Hematology
-- ---------------------------------------------------------------------------
select public.lab_seed_test('CBC', 'Complete Blood Count (CBC)', 'Hematology', 'CBC', 'EDTA Whole Blood', 'in_house', 2, 100);
select public.lab_seed_component('CBC', 'hb',    'Hemoglobin (Hb)',         'g/dL',   12.0, 17.5, 7.0, 20.0, 1, 1,  p_mlow => 13.5, p_mhigh => 17.5, p_flow => 12.0, p_fhigh => 15.5);
select public.lab_seed_component('CBC', 'wbc',   'White Blood Cells (WBC)', '10³/µL', 4.5,  11.0, 2.0, 30.0, 1, 2);
select public.lab_seed_component('CBC', 'rbc',   'Red Blood Cells (RBC)',   '10⁶/µL', 4.2,  5.9,  null, null, 2, 3, p_mlow => 4.7, p_mhigh => 6.1, p_flow => 4.2, p_fhigh => 5.4);
select public.lab_seed_component('CBC', 'hct',   'Hematocrit (Hct)',        '%',      37.0, 52.0, 20.0, 60.0, 1, 4, p_mlow => 42.0, p_mhigh => 52.0, p_flow => 37.0, p_fhigh => 47.0);
select public.lab_seed_component('CBC', 'plt',   'Platelets (PLT)',         '10³/µL', 150,  450,  50,   1000, 0, 5);
select public.lab_seed_component('CBC', 'mcv',   'Mean Corpuscular Volume (MCV)', 'fL', 80.0, 100.0, null, null, 1, 6);
select public.lab_seed_component('CBC', 'mch',   'Mean Corpuscular Hb (MCH)',     'pg', 27.0, 33.0,  null, null, 1, 7);
select public.lab_seed_component('CBC', 'mchc',  'MCH Concentration (MCHC)',   'g/dL', 32.0, 36.0,  null, null, 1, 8);
select public.lab_seed_component('CBC', 'rdw',   'Red Cell Distribution Width (RDW)', '%', 11.5, 14.5, null, null, 1, 9);
select public.lab_seed_component('CBC', 'neuts', 'Neutrophils',  '%', 40.0, 75.0, null, null, 1, 10);
select public.lab_seed_component('CBC', 'lymps', 'Lymphocytes',  '%', 20.0, 45.0, null, null, 1, 11);
select public.lab_seed_component('CBC', 'monos', 'Monocytes',    '%', 2.0,  10.0, null, null, 1, 12);
select public.lab_seed_component('CBC', 'eos',   'Eosinophils',  '%', 1.0,  6.0,  null, null, 1, 13);
select public.lab_seed_component('CBC', 'basos', 'Basophils',    '%', 0.0,  1.0,  null, null, 1, 14);

select public.lab_seed_test('ESR', 'Erythrocyte Sedimentation Rate (ESR)', 'Hematology', 'Inflammation', 'EDTA Whole Blood', 'in_house', 2, 110);
select public.lab_seed_component('ESR', 'esr', 'ESR (1 hour)', 'mm/hr', 0, 20, null, null, 0, 1, p_mlow => 0, p_mhigh => 15, p_flow => 0, p_fhigh => 20);

select public.lab_seed_test('RETIC', 'Reticulocyte Count', 'Hematology', 'Red Cell', 'EDTA Whole Blood', 'in_house', 4, 120);
select public.lab_seed_component('RETIC', 'retic', 'Reticulocytes', '%', 0.5, 2.5, null, null, 1, 1);

select public.lab_seed_test('PBF', 'Peripheral Blood Film', 'Hematology', 'Morphology', 'EDTA Whole Blood', 'in_house', 4, 130);
select public.lab_seed_component('PBF', 'film', 'Film Report', null, p_dp => 0, p_sort => 1, p_type => 'text', p_text => 'Normal red cell, white cell and platelet morphology');

select public.lab_seed_test('SICKLE', 'Sickling Test', 'Hematology', 'Hemoglobinopathy', 'EDTA Whole Blood', 'in_house', 2, 140);
select public.lab_seed_component('SICKLE', 'sickle', 'Sickling', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Negative', 'Positive'], p_text => 'Negative');

select public.lab_seed_test('G6PD', 'G6PD Screen', 'Hematology', 'Enzymopathy', 'EDTA Whole Blood', 'in_house', 4, 150,
  'Screen before primaquine or dapsone.');
select public.lab_seed_component('G6PD', 'g6pd', 'G6PD Activity', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Normal', 'Deficient'], p_text => 'Normal');

select public.lab_seed_test('HBEP_EXT', 'Hemoglobin Electrophoresis (Send-Out)', 'Hematology', 'Hemoglobinopathy', 'EDTA Whole Blood', 'send_out', 168, 160,
  null, 'Regional Reference Laboratory');
select public.lab_seed_component('HBEP_EXT', 'pattern', 'Hemoglobin Pattern', null, p_dp => 0, p_sort => 1, p_type => 'text', p_text => 'AA');

-- ---------------------------------------------------------------------------
-- Coagulation
-- ---------------------------------------------------------------------------
select public.lab_seed_test('COAG', 'Coagulation Profile (PT / INR / APTT)', 'Coagulation', 'Coagulation', 'Citrate Plasma', 'in_house', 2, 200,
  'Fill the citrate tube to the line; an underfilled tube prolongs the times.');
select public.lab_seed_component('COAG', 'pt',  'Prothrombin Time (PT)', 's', 11.0, 13.5, null, 30.0, 1, 1);
select public.lab_seed_component('COAG', 'inr', 'INR', null, 0.8, 1.2, null, 5.0, 2, 2);
select public.lab_seed_component('COAG', 'ptt', 'APTT', 's', 25.0, 35.0, null, 100.0, 1, 3);

select public.lab_seed_test('FIB', 'Fibrinogen', 'Coagulation', 'Coagulation', 'Citrate Plasma', 'in_house', 2, 210);
select public.lab_seed_component('FIB', 'fib', 'Fibrinogen', 'mg/dL', 200, 400, 100, null, 0, 1);

select public.lab_seed_test('DDIMER', 'D-Dimer', 'Coagulation', 'Fibrinolysis', 'Citrate Plasma', 'in_house', 2, 220);
select public.lab_seed_component('DDIMER', 'ddimer', 'D-Dimer', 'ng/mL FEU', 0, 500, null, null, 0, 1);

-- ---------------------------------------------------------------------------
-- Chemistry
-- ---------------------------------------------------------------------------
select public.lab_seed_test('GLUC', 'Random Blood Sugar (RBS)', 'Chemistry', 'Glucose', 'Whole Blood / Fluoride Oxalate', 'in_house', 2, 300);
select public.lab_seed_component('GLUC', 'glucose', 'Glucose', 'mg/dL', 70, 140, 50, 400, 0, 1);

select public.lab_seed_test('FBS', 'Fasting Blood Sugar (FBS)', 'Chemistry', 'Glucose', 'Fluoride Oxalate Plasma', 'in_house', 2, 302, 'Fasting 8 hours.');
select public.lab_seed_component('FBS', 'glucose', 'Fasting Glucose', 'mg/dL', 70, 100, 50, 400, 0, 1);

select public.lab_seed_test('HBA1C', 'Glycated Hemoglobin (HbA1c)', 'Chemistry', 'Glucose', 'EDTA Whole Blood', 'in_house', 24, 305);
select public.lab_seed_component('HBA1C', 'hba1c', 'HbA1c', '%', 4.0, 5.6, null, null, 1, 1);

select public.lab_seed_test('RFT', 'Renal Function Test (Urea / Creatinine)', 'Chemistry', 'Renal', 'Serum / Plasma (Heparin)', 'in_house', 2, 310);
select public.lab_seed_component('RFT', 'bun',        'Blood Urea Nitrogen (BUN)', 'mg/dL', 7.0, 20.0, null, 80.0, 1, 1);
select public.lab_seed_component('RFT', 'creatinine', 'Creatinine', 'mg/dL', 0.6, 1.2, null, 5.0, 2, 2, p_mlow => 0.7, p_mhigh => 1.3, p_flow => 0.6, p_fhigh => 1.1);

select public.lab_seed_test('URIC', 'Uric Acid', 'Chemistry', 'Renal', 'Serum / Plasma (Heparin)', 'in_house', 2, 315);
select public.lab_seed_component('URIC', 'uric', 'Uric Acid', 'mg/dL', 2.6, 7.2, null, null, 1, 1, p_mlow => 3.5, p_mhigh => 7.2, p_flow => 2.6, p_fhigh => 6.0);

select public.lab_seed_test('LFT', 'Liver Function Test (LFT)', 'Chemistry', 'Liver', 'Serum / Plasma (Heparin)', 'in_house', 2, 320);
select public.lab_seed_component('LFT', 'alt',   'ALT (SGPT)', 'U/L', 7, 56, null, null, 0, 1);
select public.lab_seed_component('LFT', 'ast',   'AST (SGOT)', 'U/L', 10, 40, null, null, 0, 2);
select public.lab_seed_component('LFT', 'alp',   'Alkaline Phosphatase (ALP)', 'U/L', 40, 130, null, null, 0, 3);
select public.lab_seed_component('LFT', 'ggt',   'Gamma-GT (GGT)', 'U/L', 9, 48, null, null, 0, 4);
select public.lab_seed_component('LFT', 'tbili', 'Total Bilirubin', 'mg/dL', 0.2, 1.2, null, 15.0, 1, 5);
select public.lab_seed_component('LFT', 'dbili', 'Direct Bilirubin', 'mg/dL', 0.0, 0.3, null, null, 1, 6);
select public.lab_seed_component('LFT', 'tprot', 'Total Protein', 'g/dL', 6.0, 8.3, null, null, 1, 7);
select public.lab_seed_component('LFT', 'alb',   'Albumin', 'g/dL', 3.5, 5.0, 1.5, null, 1, 8);

select public.lab_seed_test('LIPID', 'Lipid Profile', 'Chemistry', 'Lipids', 'Serum', 'in_house', 4, 330, 'Fasting 12 hours.');
select public.lab_seed_component('LIPID', 'tc',  'Total Cholesterol', 'mg/dL', 0, 200, null, null, 0, 1);
select public.lab_seed_component('LIPID', 'tg',  'Triglycerides', 'mg/dL', 0, 150, null, null, 0, 2);
select public.lab_seed_component('LIPID', 'hdl', 'HDL Cholesterol', 'mg/dL', 40, null, null, null, 0, 3);
select public.lab_seed_component('LIPID', 'ldl', 'LDL Cholesterol', 'mg/dL', 0, 100, null, null, 0, 4);

select public.lab_seed_test('AMY', 'Amylase', 'Chemistry', 'Pancreas', 'Serum', 'in_house', 2, 340);
select public.lab_seed_component('AMY', 'amylase', 'Amylase', 'U/L', 30, 110, null, null, 0, 1);

select public.lab_seed_test('LIP', 'Lipase', 'Chemistry', 'Pancreas', 'Serum', 'in_house', 2, 345);
select public.lab_seed_component('LIP', 'lipase', 'Lipase', 'U/L', 10, 140, null, null, 0, 1);

select public.lab_seed_test('CK', 'Creatine Kinase (CK Total)', 'Chemistry', 'Muscle', 'Serum', 'in_house', 2, 350,
  'Crush injury and rhabdomyolysis: repeat daily while rising.');
select public.lab_seed_component('CK', 'ck', 'CK Total', 'U/L', 30, 200, null, 5000, 0, 1);

select public.lab_seed_test('LDH', 'Lactate Dehydrogenase (LDH)', 'Chemistry', 'Enzymes', 'Serum', 'in_house', 2, 355);
select public.lab_seed_component('LDH', 'ldh', 'LDH', 'U/L', 140, 280, null, null, 0, 1);

select public.lab_seed_test('CRP', 'C-Reactive Protein (CRP)', 'Chemistry', 'Inflammation', 'Serum', 'in_house', 2, 360);
select public.lab_seed_component('CRP', 'crp', 'CRP', 'mg/L', 0, 5, null, null, 1, 1);

select public.lab_seed_test('PCT', 'Procalcitonin', 'Chemistry', 'Inflammation', 'Serum', 'in_house', 4, 365);
select public.lab_seed_component('PCT', 'pct', 'Procalcitonin', 'ng/mL', 0, 0.5, null, null, 2, 1);

-- ---------------------------------------------------------------------------
-- Electrolytes
-- ---------------------------------------------------------------------------
select public.lab_seed_test('LYTES', 'Electrolytes Panel', 'Electrolytes', 'Electrolytes', 'Serum / Plasma (Heparin)', 'in_house', 2, 400);
select public.lab_seed_component('LYTES', 'na',   'Sodium (Na+)',        'mmol/L', 135.0, 145.0, 120.0, 160.0, 1, 1);
select public.lab_seed_component('LYTES', 'k',    'Potassium (K+)',      'mmol/L', 3.5,   5.0,   2.8,   6.2,   2, 2);
select public.lab_seed_component('LYTES', 'cl',   'Chloride (Cl-)',      'mmol/L', 96.0,  106.0, 80.0,  125.0, 1, 3);
select public.lab_seed_component('LYTES', 'hco3', 'Bicarbonate (HCO3-)', 'mmol/L', 22.0,  29.0,  12.0,  38.0,  1, 4);

select public.lab_seed_test('CA', 'Calcium (Total)', 'Electrolytes', 'Minerals', 'Serum', 'in_house', 2, 410);
select public.lab_seed_component('CA', 'ca', 'Calcium', 'mg/dL', 8.5, 10.5, 6.0, 13.0, 1, 1);

select public.lab_seed_test('MG', 'Magnesium', 'Electrolytes', 'Minerals', 'Serum', 'in_house', 2, 420);
select public.lab_seed_component('MG', 'mg', 'Magnesium', 'mg/dL', 1.7, 2.4, 1.0, 4.9, 1, 1);

select public.lab_seed_test('PO4', 'Phosphate', 'Electrolytes', 'Minerals', 'Serum', 'in_house', 2, 430);
select public.lab_seed_component('PO4', 'po4', 'Phosphate', 'mg/dL', 2.5, 4.5, 1.0, null, 1, 1);

-- ---------------------------------------------------------------------------
-- Endocrinology
-- ---------------------------------------------------------------------------
select public.lab_seed_test('TSH_EXT', 'Thyroid Stimulating Hormone (Send-Out)', 'Endocrinology', 'Thyroid', 'Serum', 'send_out', 72, 500, null, 'Regional Reference Laboratory');
select public.lab_seed_component('TSH_EXT', 'tsh', 'TSH', 'mIU/L', 0.4, 4.0, null, null, 2, 1);

select public.lab_seed_test('FT4_EXT', 'Free T4 (Send-Out)', 'Endocrinology', 'Thyroid', 'Serum', 'send_out', 72, 510, null, 'Regional Reference Laboratory');
select public.lab_seed_component('FT4_EXT', 'ft4', 'Free T4', 'ng/dL', 0.8, 1.8, null, null, 2, 1);

select public.lab_seed_test('BHCG', 'Serum β-hCG (Quantitative)', 'Endocrinology', 'Pregnancy', 'Serum', 'in_house', 4, 520);
select public.lab_seed_component('BHCG', 'bhcg', 'β-hCG', 'mIU/mL', 0, 5, null, null, 0, 1, p_text => '< 5 (non-pregnant)');

-- ---------------------------------------------------------------------------
-- Cardiac Markers
-- ---------------------------------------------------------------------------
select public.lab_seed_test('TROP', 'Troponin I (Point of Care)', 'Cardiac Markers', 'Cardiac', 'Whole Blood / Serum', 'point_of_care', 1, 600,
  'Repeat at 3 to 6 hours if the first result is negative and suspicion remains.');
select public.lab_seed_component('TROP', 'tropi', 'Troponin I', 'ng/mL', 0, 0.04, null, 0.5, 3, 1);

select public.lab_seed_test('CKMB', 'CK-MB', 'Cardiac Markers', 'Cardiac', 'Serum', 'in_house', 2, 610);
select public.lab_seed_component('CKMB', 'ckmb', 'CK-MB', 'U/L', 0, 25, null, null, 0, 1);

-- ---------------------------------------------------------------------------
-- Blood Gas & Point of Care
-- ---------------------------------------------------------------------------
select public.lab_seed_test('BGA', 'Blood Gas Analysis', 'Blood Gas & Point of Care', 'Blood Gas', 'Heparinised Whole Blood (arterial or venous)', 'point_of_care', 1, 700,
  'Run within 15 minutes of sampling; note arterial or venous on the request.');
select public.lab_seed_component('BGA', 'ph',   'pH', null, 7.35, 7.45, 7.20, 7.60, 2, 1);
select public.lab_seed_component('BGA', 'pco2', 'pCO2', 'mmHg', 35, 45, 20, 70, 0, 2);
select public.lab_seed_component('BGA', 'po2',  'pO2', 'mmHg', 80, 100, 40, null, 0, 3);
select public.lab_seed_component('BGA', 'hco3', 'Bicarbonate (HCO3-)', 'mmol/L', 22.0, 26.0, 12.0, 38.0, 1, 4);
select public.lab_seed_component('BGA', 'be',   'Base Excess', 'mmol/L', -2.0, 2.0, -10.0, null, 1, 5);
select public.lab_seed_component('BGA', 'lact', 'Lactate', 'mmol/L', 0.5, 2.0, null, 4.0, 1, 6);
select public.lab_seed_component('BGA', 'sao2', 'Oxygen Saturation', '%', 95, 100, 85, null, 0, 7);

select public.lab_seed_test('LACT', 'Lactate (Point of Care)', 'Blood Gas & Point of Care', 'Perfusion', 'Whole Blood', 'point_of_care', 1, 710);
select public.lab_seed_component('LACT', 'lact', 'Lactate', 'mmol/L', 0.5, 2.0, null, 4.0, 1, 1);

select public.lab_seed_test('GLUC_POC', 'Capillary Glucose (Glucometer)', 'Blood Gas & Point of Care', 'Glucose', 'Capillary Whole Blood', 'point_of_care', 1, 720);
select public.lab_seed_component('GLUC_POC', 'glucose', 'Glucose', 'mg/dL', 70, 140, 50, 400, 0, 1);

select public.lab_seed_test('KET', 'Blood Ketones (Point of Care)', 'Blood Gas & Point of Care', 'Glucose', 'Capillary Whole Blood', 'point_of_care', 1, 730);
select public.lab_seed_component('KET', 'bhb', 'β-Hydroxybutyrate', 'mmol/L', 0, 0.6, null, 3.0, 1, 1);

-- ---------------------------------------------------------------------------
-- Urinalysis
-- ---------------------------------------------------------------------------
select public.lab_seed_test('UA', 'Urinalysis (Dipstick)', 'Urinalysis', 'Dipstick', 'Urine (midstream)', 'in_house', 1, 800);
select public.lab_seed_component('UA', 'colour',   'Colour', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Pale yellow', 'Yellow', 'Dark yellow', 'Amber', 'Red', 'Brown'], p_text => 'Yellow');
select public.lab_seed_component('UA', 'clarity',  'Appearance', null, p_dp => 0, p_sort => 2, p_type => 'select', p_options => array['Clear', 'Slightly turbid', 'Turbid'], p_text => 'Clear');
select public.lab_seed_component('UA', 'sg',       'Specific Gravity', null, 1.005, 1.030, null, null, 3, 3);
select public.lab_seed_component('UA', 'ph',       'pH', null, 4.5, 8.0, null, null, 1, 4);
select public.lab_seed_component('UA', 'protein',  'Protein', null, p_dp => 0, p_sort => 5, p_type => 'select', p_options => array['Negative', 'Trace', '1+', '2+', '3+', '4+'], p_text => 'Negative');
select public.lab_seed_component('UA', 'glucose',  'Glucose', null, p_dp => 0, p_sort => 6, p_type => 'select', p_options => array['Negative', 'Trace', '1+', '2+', '3+', '4+'], p_text => 'Negative');
select public.lab_seed_component('UA', 'ketones',  'Ketones', null, p_dp => 0, p_sort => 7, p_type => 'select', p_options => array['Negative', 'Trace', '1+', '2+', '3+'], p_text => 'Negative');
select public.lab_seed_component('UA', 'blood',    'Blood', null, p_dp => 0, p_sort => 8, p_type => 'select', p_options => array['Negative', 'Trace', '1+', '2+', '3+'], p_text => 'Negative');
select public.lab_seed_component('UA', 'nitrite',  'Nitrite', null, p_dp => 0, p_sort => 9, p_type => 'select', p_options => array['Negative', 'Positive'], p_text => 'Negative');
select public.lab_seed_component('UA', 'leuk',     'Leukocyte Esterase', null, p_dp => 0, p_sort => 10, p_type => 'select', p_options => array['Negative', 'Trace', '1+', '2+', '3+'], p_text => 'Negative');
select public.lab_seed_component('UA', 'urobil',   'Urobilinogen', null, p_dp => 0, p_sort => 11, p_type => 'select', p_options => array['Normal', '1+', '2+', '3+'], p_text => 'Normal');
select public.lab_seed_component('UA', 'bili',     'Bilirubin', null, p_dp => 0, p_sort => 12, p_type => 'select', p_options => array['Negative', '1+', '2+', '3+'], p_text => 'Negative');

select public.lab_seed_test('UMIC', 'Urine Microscopy', 'Urinalysis', 'Microscopy', 'Urine (midstream)', 'in_house', 2, 810);
select public.lab_seed_component('UMIC', 'uwbc',     'White Cells', '/HPF', 0, 5, null, null, 0, 1);
select public.lab_seed_component('UMIC', 'urbc',     'Red Cells', '/HPF', 0, 2, null, null, 0, 2);
select public.lab_seed_component('UMIC', 'epith',    'Epithelial Cells', null, p_dp => 0, p_sort => 3, p_type => 'select', p_options => array['None', 'Few', 'Moderate', 'Many'], p_text => 'Few');
select public.lab_seed_component('UMIC', 'bacteria', 'Bacteria', null, p_dp => 0, p_sort => 4, p_type => 'select', p_options => array['None', 'Few', 'Moderate', 'Many'], p_text => 'None');
select public.lab_seed_component('UMIC', 'casts',    'Casts', null, p_dp => 0, p_sort => 5, p_type => 'text', p_text => 'None seen');
select public.lab_seed_component('UMIC', 'crystals', 'Crystals', null, p_dp => 0, p_sort => 6, p_type => 'text', p_text => 'None seen');

select public.lab_seed_test('UPT', 'Urine Pregnancy Test (hCG)', 'Urinalysis', 'Pregnancy', 'Urine (first morning preferred)', 'in_house', 1, 820);
select public.lab_seed_component('UPT', 'hcg', 'Urine hCG', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Negative', 'Positive'], p_text => 'Negative');

-- ---------------------------------------------------------------------------
-- Microbiology
-- ---------------------------------------------------------------------------
select public.lab_seed_test('BCX_EXT', 'Blood Culture & Sensitivity (Send-Out)', 'Microbiology', 'Bacteriology', 'Blood Culture Bottles', 'send_out', 72, 900, null, 'ICRC Regional Reference Lab');
select public.lab_seed_component('BCX_EXT', 'growth',      'Growth', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['No growth at 5 days', 'Growth'], p_text => 'No growth at 5 days');
select public.lab_seed_component('BCX_EXT', 'organism',    'Organism', null, p_dp => 0, p_sort => 2, p_type => 'text');
select public.lab_seed_component('BCX_EXT', 'sensitivity', 'Sensitivity', null, p_dp => 0, p_sort => 3, p_type => 'text');

select public.lab_seed_test('GRAM', 'Gram Stain', 'Microbiology', 'Microscopy', 'Swab / Pus / Fluid', 'in_house', 2, 910);
select public.lab_seed_component('GRAM', 'gram', 'Gram Stain Report', null, p_dp => 0, p_sort => 1, p_type => 'text', p_text => 'No organisms seen');

select public.lab_seed_test('WSCS', 'Wound Swab Culture & Sensitivity', 'Microbiology', 'Bacteriology', 'Wound Swab (Amies transport medium)', 'in_house', 72, 920,
  'Swab the wound base after cleaning, not the surface exudate.');
select public.lab_seed_component('WSCS', 'growth',      'Growth', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['No growth', 'Scanty', 'Moderate', 'Heavy'], p_text => 'No growth');
select public.lab_seed_component('WSCS', 'organism',    'Organism', null, p_dp => 0, p_sort => 2, p_type => 'text');
select public.lab_seed_component('WSCS', 'sensitivity', 'Sensitivity', null, p_dp => 0, p_sort => 3, p_type => 'text');

select public.lab_seed_test('UCS', 'Urine Culture & Sensitivity', 'Microbiology', 'Bacteriology', 'Urine (midstream, sterile container)', 'in_house', 48, 930);
select public.lab_seed_component('UCS', 'count',       'Colony Count', 'CFU/mL', p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['No growth', '< 10⁴', '10⁴ – 10⁵', '> 10⁵'], p_text => 'No growth');
select public.lab_seed_component('UCS', 'organism',    'Organism', null, p_dp => 0, p_sort => 2, p_type => 'text');
select public.lab_seed_component('UCS', 'sensitivity', 'Sensitivity', null, p_dp => 0, p_sort => 3, p_type => 'text');

select public.lab_seed_test('STOOLCX', 'Stool Culture', 'Microbiology', 'Bacteriology', 'Stool', 'in_house', 72, 940);
select public.lab_seed_component('STOOLCX', 'organism',    'Pathogen Isolated', null, p_dp => 0, p_sort => 1, p_type => 'text', p_text => 'No enteric pathogen isolated');
select public.lab_seed_component('STOOLCX', 'sensitivity', 'Sensitivity', null, p_dp => 0, p_sort => 2, p_type => 'text');

select public.lab_seed_test('AFB', 'Sputum AFB Smear (Ziehl-Neelsen)', 'Microbiology', 'Mycobacteriology', 'Sputum (early morning)', 'in_house', 4, 950,
  'Two specimens: spot and early morning.');
select public.lab_seed_component('AFB', 'afb', 'Acid-Fast Bacilli', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Negative', 'Scanty', '1+', '2+', '3+'], p_text => 'Negative');

select public.lab_seed_test('XPERT_EXT', 'GeneXpert MTB/RIF (Send-Out)', 'Microbiology', 'Mycobacteriology', 'Sputum', 'send_out', 48, 960, null, 'National TB Reference Laboratory');
select public.lab_seed_component('XPERT_EXT', 'mtb', 'MTB', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Not detected', 'Detected (very low)', 'Detected (low)', 'Detected (medium)', 'Detected (high)', 'Invalid'], p_text => 'Not detected');
select public.lab_seed_component('XPERT_EXT', 'rif', 'Rifampicin Resistance', null, p_dp => 0, p_sort => 2, p_type => 'select', p_options => array['Not applicable', 'Not detected', 'Detected', 'Indeterminate'], p_text => 'Not applicable');

select public.lab_seed_test('CSFCX', 'CSF Culture & Sensitivity', 'Microbiology', 'Bacteriology', 'CSF (sterile container)', 'in_house', 72, 970,
  'Deliver to the laboratory immediately; do not refrigerate.');
select public.lab_seed_component('CSFCX', 'growth',      'Growth', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['No growth', 'Growth'], p_text => 'No growth');
select public.lab_seed_component('CSFCX', 'organism',    'Organism', null, p_dp => 0, p_sort => 2, p_type => 'text');
select public.lab_seed_component('CSFCX', 'sensitivity', 'Sensitivity', null, p_dp => 0, p_sort => 3, p_type => 'text');

-- ---------------------------------------------------------------------------
-- Serology & Immunology
-- ---------------------------------------------------------------------------
select public.lab_seed_test('HIV', 'HIV Rapid Test', 'Serology & Immunology', 'Viral', 'Whole Blood / Serum', 'in_house', 1, 1000,
  'Counsel before and after. A reactive result is confirmed by the national testing algorithm before it is given.');
select public.lab_seed_component('HIV', 'hiv', 'HIV 1/2 Antibody', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Non-reactive', 'Reactive', 'Invalid'], p_text => 'Non-reactive');

select public.lab_seed_test('HBSAG', 'Hepatitis B Surface Antigen (HBsAg)', 'Serology & Immunology', 'Viral', 'Serum / Whole Blood', 'in_house', 1, 1010);
select public.lab_seed_component('HBSAG', 'hbsag', 'HBsAg', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Non-reactive', 'Reactive', 'Invalid'], p_text => 'Non-reactive');

select public.lab_seed_test('HCV', 'Hepatitis C Antibody (Anti-HCV)', 'Serology & Immunology', 'Viral', 'Serum / Whole Blood', 'in_house', 1, 1020);
select public.lab_seed_component('HCV', 'hcv', 'Anti-HCV', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Non-reactive', 'Reactive', 'Invalid'], p_text => 'Non-reactive');

select public.lab_seed_test('SYPH', 'Syphilis Serology (RPR / TPHA)', 'Serology & Immunology', 'Bacterial', 'Serum', 'in_house', 2, 1030);
select public.lab_seed_component('SYPH', 'rpr',   'RPR / VDRL', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Non-reactive', 'Reactive'], p_text => 'Non-reactive');
select public.lab_seed_component('SYPH', 'titre', 'RPR Titre', null, p_dp => 0, p_sort => 2, p_type => 'text');
select public.lab_seed_component('SYPH', 'tpha',  'TPHA', null, p_dp => 0, p_sort => 3, p_type => 'select', p_options => array['Not done', 'Non-reactive', 'Reactive'], p_text => 'Non-reactive');

select public.lab_seed_test('TTI', 'Transfusion Screen (HIV / HBsAg / HCV / Syphilis)', 'Serology & Immunology', 'Transfusion', 'Serum / Whole Blood', 'in_house', 2, 1040,
  'Donor screening. A reactive result defers the donation and is referred for confirmation.');
select public.lab_seed_component('TTI', 'hiv',   'HIV 1/2', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Non-reactive', 'Reactive'], p_text => 'Non-reactive');
select public.lab_seed_component('TTI', 'hbsag', 'HBsAg', null, p_dp => 0, p_sort => 2, p_type => 'select', p_options => array['Non-reactive', 'Reactive'], p_text => 'Non-reactive');
select public.lab_seed_component('TTI', 'hcv',   'Anti-HCV', null, p_dp => 0, p_sort => 3, p_type => 'select', p_options => array['Non-reactive', 'Reactive'], p_text => 'Non-reactive');
select public.lab_seed_component('TTI', 'syph',  'Syphilis', null, p_dp => 0, p_sort => 4, p_type => 'select', p_options => array['Non-reactive', 'Reactive'], p_text => 'Non-reactive');

-- ---------------------------------------------------------------------------
-- Parasitology
-- ---------------------------------------------------------------------------
select public.lab_seed_test('MRDT', 'Malaria Rapid Diagnostic Test', 'Parasitology', 'Malaria', 'Capillary / EDTA Whole Blood', 'in_house', 1, 1100);
select public.lab_seed_component('MRDT', 'mrdt', 'Malaria RDT', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Negative', 'P. falciparum', 'Pan-species (non-falciparum)', 'P. falciparum + Pan', 'Invalid'], p_text => 'Negative');

select public.lab_seed_test('MSMEAR', 'Malaria Thick & Thin Film', 'Parasitology', 'Malaria', 'EDTA Whole Blood', 'in_house', 2, 1110);
select public.lab_seed_component('MSMEAR', 'species',     'Species', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['No parasites seen', 'P. falciparum', 'P. vivax', 'P. ovale', 'P. malariae', 'Mixed'], p_text => 'No parasites seen');
select public.lab_seed_component('MSMEAR', 'parasitaemia', 'Parasitaemia', '%', 0, 0, null, 5, 2, 2, p_text => '0 %');
select public.lab_seed_component('MSMEAR', 'gametocytes', 'Gametocytes', null, p_dp => 0, p_sort => 3, p_type => 'select', p_options => array['Absent', 'Present'], p_text => 'Absent');

select public.lab_seed_test('STOOLOP', 'Stool Microscopy (Ova & Parasites)', 'Parasitology', 'Intestinal', 'Stool', 'in_house', 2, 1120);
select public.lab_seed_component('STOOLOP', 'appearance', 'Appearance', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Formed', 'Semi-formed', 'Loose', 'Watery', 'Bloody', 'Mucoid'], p_text => 'Formed');
select public.lab_seed_component('STOOLOP', 'ova',        'Ova / Cysts / Trophozoites', null, p_dp => 0, p_sort => 2, p_type => 'text', p_text => 'None seen');
select public.lab_seed_component('STOOLOP', 'swbc',       'Pus Cells', '/HPF', 0, 5, null, null, 0, 3);
select public.lab_seed_component('STOOLOP', 'srbc',       'Red Cells', '/HPF', 0, 0, null, null, 0, 4);

-- ---------------------------------------------------------------------------
-- Blood Bank
-- ---------------------------------------------------------------------------
select public.lab_seed_test('ABORH', 'ABO & Rh(D) Blood Group', 'Blood Bank', 'Grouping', 'EDTA Whole Blood', 'in_house', 1, 1200,
  'A group is confirmed only on two samples drawn separately; record it through the blood group workflow, not from one result.');
select public.lab_seed_component('ABORH', 'abo', 'ABO Group', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['A', 'B', 'AB', 'O']);
select public.lab_seed_component('ABORH', 'rh',  'Rh(D)', null, p_dp => 0, p_sort => 2, p_type => 'select', p_options => array['Positive', 'Negative']);

select public.lab_seed_test('XM', 'Crossmatch', 'Blood Bank', 'Compatibility', 'EDTA Whole Blood', 'in_house', 1, 1210);
select public.lab_seed_component('XM', 'unit',   'Unit Number', null, p_dp => 0, p_sort => 1, p_type => 'text');
select public.lab_seed_component('XM', 'result', 'Compatibility', null, p_dp => 0, p_sort => 2, p_type => 'select', p_options => array['Compatible', 'Incompatible'], p_text => 'Compatible');

select public.lab_seed_test('DAT', 'Direct Antiglobulin Test (Coombs)', 'Blood Bank', 'Immunohematology', 'EDTA Whole Blood', 'in_house', 2, 1220);
select public.lab_seed_component('DAT', 'dat', 'DAT', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Negative', 'Positive'], p_text => 'Negative');

select public.lab_seed_test('IAT', 'Antibody Screen (Indirect Coombs)', 'Blood Bank', 'Immunohematology', 'EDTA Whole Blood', 'in_house', 2, 1230);
select public.lab_seed_component('IAT', 'iat', 'Antibody Screen', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Negative', 'Positive'], p_text => 'Negative');

-- ---------------------------------------------------------------------------
-- Body Fluids
-- ---------------------------------------------------------------------------
select public.lab_seed_test('CSF', 'CSF Analysis', 'Body Fluids', 'CSF', 'CSF (3 sterile tubes)', 'in_house', 2, 1300,
  'Deliver immediately. Cell count on tube 3; glucose with a paired blood glucose.');
select public.lab_seed_component('CSF', 'appearance', 'Appearance', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Clear', 'Turbid', 'Bloody', 'Xanthochromic'], p_text => 'Clear');
select public.lab_seed_component('CSF', 'wbc',     'White Cells', '/µL', 0, 5, null, 100, 0, 2);
select public.lab_seed_component('CSF', 'rbc',     'Red Cells', '/µL', 0, 0, null, null, 0, 3);
select public.lab_seed_component('CSF', 'neut',    'Neutrophils', '%', 0, 10, null, null, 0, 4);
select public.lab_seed_component('CSF', 'protein', 'Protein', 'mg/dL', 15, 45, null, null, 0, 5);
select public.lab_seed_component('CSF', 'glucose', 'Glucose', 'mg/dL', 40, 70, 20, null, 0, 6);
select public.lab_seed_component('CSF', 'gram',    'Gram Stain', null, p_dp => 0, p_sort => 7, p_type => 'text', p_text => 'No organisms seen');

select public.lab_seed_test('FLUID', 'Pleural / Ascitic Fluid Analysis', 'Body Fluids', 'Serous Fluid', 'Fluid (EDTA and plain tubes)', 'in_house', 2, 1310,
  'Send a paired serum protein and LDH for Light''s criteria.');
select public.lab_seed_component('FLUID', 'site',       'Site', null, p_dp => 0, p_sort => 1, p_type => 'select', p_options => array['Pleural', 'Ascitic', 'Pericardial', 'Synovial', 'Other']);
select public.lab_seed_component('FLUID', 'appearance', 'Appearance', null, p_dp => 0, p_sort => 2, p_type => 'select', p_options => array['Clear', 'Turbid', 'Bloody', 'Purulent', 'Chylous'], p_text => 'Clear');
select public.lab_seed_component('FLUID', 'wbc',     'White Cells', '/µL', 0, 1000, null, null, 0, 3);
select public.lab_seed_component('FLUID', 'neut',    'Neutrophils', '%', 0, 50, null, null, 0, 4);
select public.lab_seed_component('FLUID', 'protein', 'Protein', 'g/dL', 0, 3.0, null, null, 1, 5);
select public.lab_seed_component('FLUID', 'glucose', 'Glucose', 'mg/dL', 60, null, null, null, 0, 6);
select public.lab_seed_component('FLUID', 'ldh',     'LDH', 'U/L', 0, 200, null, null, 0, 7);
select public.lab_seed_component('FLUID', 'gram',    'Gram Stain', null, p_dp => 0, p_sort => 8, p_type => 'text', p_text => 'No organisms seen');

-- ---------------------------------------------------------------------------
-- Pathology
-- ---------------------------------------------------------------------------
select public.lab_seed_test('HISTO_EXT', 'Histopathology & Biopsy (Send-Out)', 'Pathology', 'Anatomic Pathology', 'Formalin Fixed Tissue', 'send_out', 120, 1400, null, 'External Referral Pathology Center');
select public.lab_seed_component('HISTO_EXT', 'report', 'Histology Report', null, p_dp => 0, p_sort => 1, p_type => 'text');

select public.lab_seed_test('FNAC_EXT', 'Fine Needle Aspiration Cytology (Send-Out)', 'Pathology', 'Cytology', 'Air-dried and fixed smears', 'send_out', 120, 1410, null, 'External Referral Pathology Center');
select public.lab_seed_component('FNAC_EXT', 'report', 'Cytology Report', null, p_dp => 0, p_sort => 1, p_type => 'text');

-- ---------------------------------------------------------------------------
-- Toxicology & Drug Levels
-- ---------------------------------------------------------------------------
select public.lab_seed_test('PARA_EXT', 'Paracetamol Level (Send-Out)', 'Toxicology & Drug Levels', 'Overdose', 'Serum', 'send_out', 24, 1500,
  'Record the time since ingestion on the request; the level is read against the nomogram.', 'Regional Reference Laboratory');
select public.lab_seed_component('PARA_EXT', 'para', 'Paracetamol', 'µg/mL', p_dp => 0, p_sort => 1, p_text => 'Interpret against the nomogram by time since ingestion');

-- ---------------------------------------------------------------------------
-- A test that reports more than one value is a panel.
-- ---------------------------------------------------------------------------
update public.lab_tests t
set is_panel = true
where not is_panel
  and (select count(*) from public.lab_test_components c where c.lab_test_id = t.id) > 1;

drop function public.lab_seed_component(text, text, text, text, numeric, numeric, numeric, numeric, int, int, text, text[], text, numeric, numeric, numeric, numeric);
drop function public.lab_seed_test(text, text, text, text, text, public.lab_processing_type, int, int, text, text);
