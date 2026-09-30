-- Migration: 20261020100000_reference_ranges_by_age.sql
-- Description: A reference range can depend on the patient's age.
--
-- lab_test_components carries one adult range, with a male and a female
-- variant. A child's haemoglobin of 11 g/dL was flagged low and a newborn's
-- white count of 20 flagged high, because the only ranges the trigger knew
-- were adult ones. Half the beds in a field hospital are not adults.
--
--   - lab_component_ranges holds age bands per component: [min_age_days,
--     max_age_days), optionally for one sex. A band's low/high replace the
--     adult range; its panic limits replace the component's only when set.
--   - evaluate_lab_flag picks the most specific band that applies (a sex-
--     specific band beats a general one, a narrower band beats a wider) by
--     the patient's age on the day the result is reported, and otherwise
--     flags as before. LabTestComponent.evaluateFlag picks the same way.
--   - Maintained with the catalog: manage_lab_catalog writes, any active
--     user reads.
--   - Seeded with paediatric bands for the values that differ most from
--     adult ones; the laboratory adds the rest through the catalog editor.

create table if not exists public.lab_component_ranges (
  id            uuid primary key default gen_random_uuid(),
  component_id  uuid not null references public.lab_test_components (id) on delete cascade,
  label         text not null,
  min_age_days  int  not null default 0,
  max_age_days  int,
  sex           text,
  low           numeric,
  high          numeric,
  critical_low  numeric,
  critical_high numeric,
  created_at    timestamptz not null default now(),
  constraint lab_component_ranges_age_check
    check (min_age_days >= 0 and (max_age_days is null or max_age_days > min_age_days)),
  constraint lab_component_ranges_sex_check check (sex is null or sex in ('male', 'female')),
  constraint lab_component_ranges_label_check check (length(trim(label)) > 0)
);

create index if not exists lab_component_ranges_component_idx
  on public.lab_component_ranges (component_id, min_age_days);

comment on table public.lab_component_ranges is
  'Age-band (and sex) reference ranges that override a component''s adult range.';

alter table public.lab_component_ranges enable row level security;

drop policy if exists lab_component_ranges_read on public.lab_component_ranges;
create policy lab_component_ranges_read on public.lab_component_ranges
  for select using (public.is_active_user());

drop policy if exists lab_component_ranges_admin on public.lab_component_ranges;
create policy lab_component_ranges_admin on public.lab_component_ranges
  for all using (public.has_permission('manage_lab_catalog'))
  with check (public.has_permission('manage_lab_catalog'));

grant select, insert, update, delete on public.lab_component_ranges to authenticated;

-- ---------------------------------------------------------------------------
-- The flag, by age band when one applies
-- ---------------------------------------------------------------------------
create or replace function public.evaluate_lab_flag()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_component public.lab_test_components;
  v_band      public.lab_component_ranges;
  v_sex       text;
  v_age_days  int;
  v_low       numeric;
  v_high      numeric;
  v_clow      numeric;
  v_chigh     numeric;
begin
  if new.numeric_value is null then
    return new;
  end if;
  if new.component_id is not null then
    select * into v_component from public.lab_test_components where id = new.component_id;
  end if;
  select gender::text, (coalesce(new.reported_at, now())::date - date_of_birth)
    into v_sex, v_age_days
    from public.patients where id = new.patient_id;

  if v_component.id is not null and v_age_days is not null then
    select * into v_band
      from public.lab_component_ranges r
     where r.component_id = v_component.id
       and v_age_days >= r.min_age_days
       and (r.max_age_days is null or v_age_days < r.max_age_days)
       and (r.sex is null or r.sex = v_sex)
     order by (r.sex is not null) desc,
              (coalesce(r.max_age_days, 100000) - r.min_age_days) asc
     limit 1;
  end if;

  if v_band.id is not null then
    v_low   := v_band.low;
    v_high  := v_band.high;
    v_clow  := coalesce(v_band.critical_low,  v_component.critical_low);
    v_chigh := coalesce(v_band.critical_high, v_component.critical_high);
  else
    v_clow  := v_component.critical_low;
    v_chigh := v_component.critical_high;
    if v_sex = 'male' and v_component.ref_male_low is not null and v_component.ref_male_high is not null then
      v_low  := v_component.ref_male_low;
      v_high := v_component.ref_male_high;
    elsif v_sex = 'female' and v_component.ref_female_low is not null and v_component.ref_female_high is not null then
      v_low  := v_component.ref_female_low;
      v_high := v_component.ref_female_high;
    else
      v_low  := coalesce(v_component.ref_range_low, new.ref_range_low);
      v_high := coalesce(v_component.ref_range_high, new.ref_range_high);
    end if;
  end if;

  if v_clow is not null and new.numeric_value <= v_clow then
    new.flag := 'critical_low';
    return new;
  end if;
  if v_chigh is not null and new.numeric_value >= v_chigh then
    new.flag := 'critical_high';
    return new;
  end if;
  new.flag := case
    when v_low is not null and new.numeric_value < v_low then 'low'
    when v_high is not null and new.numeric_value > v_high then 'high'
    else 'normal'
  end::public.lab_result_flag;
  -- The range the result was judged against, so the report shows the one
  -- that applied and not the adult one.
  if v_band.id is not null then
    new.ref_range_low  := v_low;
    new.ref_range_high := v_high;
    new.ref_range_text := v_band.label || ': ' || coalesce(v_low::text, '') || ' - ' || coalesce(v_high::text, '');
  end if;
  return new;
end;
$$;

comment on function public.evaluate_lab_flag() is
  'Flags a numeric lab result against the age band that applies to the '
  'patient, else the sex''s range, else the component''s, as '
  'LabTestComponent.evaluateFlag does.';

drop trigger if exists trg_eval_lab_flag on public.lab_results;
create trigger trg_eval_lab_flag
  before insert or update on public.lab_results
  for each row execute function public.evaluate_lab_flag();

-- ---------------------------------------------------------------------------
-- Paediatric bands for the values that differ most from adult ones.
-- Re-runnable: a band is added only where the component has none with the
-- same label.
-- ---------------------------------------------------------------------------
create or replace function public.lab_seed_band(
  p_test text, p_code text, p_label text, p_min int, p_max int,
  p_low numeric, p_high numeric, p_clow numeric default null, p_chigh numeric default null
) returns void language plpgsql as $$
begin
  insert into public.lab_component_ranges (component_id, label, min_age_days, max_age_days, low, high, critical_low, critical_high)
  select c.id, p_label, p_min, p_max, p_low, p_high, p_clow, p_chigh
    from public.lab_test_components c
    join public.lab_tests t on t.id = c.lab_test_id
   where t.code = p_test and c.code = p_code
     and not exists (select 1 from public.lab_component_ranges r where r.component_id = c.id and r.label = p_label);
end $$;

-- Haemoglobin, g/dL
select public.lab_seed_band('CBC', 'hb',  'Neonate (0–28 d)',   0,    28,   14.0, 24.0, 8.0, 27.0);
select public.lab_seed_band('CBC', 'hb',  'Infant (1–12 m)',    28,   365,  10.0, 14.0, 7.0, 20.0);
select public.lab_seed_band('CBC', 'hb',  'Child (1–12 y)',     365,  4380, 11.0, 15.0, 7.0, 20.0);
-- White cells, 10³/µL
select public.lab_seed_band('CBC', 'wbc', 'Neonate (0–28 d)',   0,    28,   9.0,  30.0, 4.0, 40.0);
select public.lab_seed_band('CBC', 'wbc', 'Infant (1–12 m)',    28,   365,  6.0,  17.0, 2.0, 30.0);
select public.lab_seed_band('CBC', 'wbc', 'Child (1–12 y)',     365,  4380, 5.0,  15.0, 2.0, 30.0);
-- Haematocrit, %
select public.lab_seed_band('CBC', 'hct', 'Neonate (0–28 d)',   0,    28,   42.0, 65.0, 25.0, 70.0);
select public.lab_seed_band('CBC', 'hct', 'Infant (1–12 m)',    28,   365,  30.0, 42.0, 20.0, 60.0);
select public.lab_seed_band('CBC', 'hct', 'Child (1–12 y)',     365,  4380, 33.0, 44.0, 20.0, 60.0);
-- MCV, fL
select public.lab_seed_band('CBC', 'mcv', 'Neonate (0–28 d)',   0,    28,   95.0, 120.0);
select public.lab_seed_band('CBC', 'mcv', 'Infant (1–12 m)',    28,   365,  70.0, 86.0);
select public.lab_seed_band('CBC', 'mcv', 'Child (1–12 y)',     365,  4380, 75.0, 90.0);
-- Creatinine, mg/dL
select public.lab_seed_band('RFT', 'creatinine', 'Neonate (0–28 d)', 0,   28,   0.3, 1.0, null, 2.0);
select public.lab_seed_band('RFT', 'creatinine', 'Infant (1–12 m)',  28,  365,  0.2, 0.4, null, 2.0);
select public.lab_seed_band('RFT', 'creatinine', 'Child (1–12 y)',   365, 4380, 0.3, 0.7, null, 2.5);
-- Alkaline phosphatase, U/L: high while bones grow
select public.lab_seed_band('LFT', 'alp', 'Child (0–12 y)',       0,    4380, 100, 350);
select public.lab_seed_band('LFT', 'alp', 'Adolescent (12–18 y)', 4380, 6570, 70,  400);
-- Bilirubin, mg/dL, in the first days
select public.lab_seed_band('LFT', 'tbili', 'Neonate (0–7 d)',   0,    7,    1.0, 12.0, null, 20.0);
-- Glucose, mg/dL
select public.lab_seed_band('GLUC', 'glucose', 'Neonate (0–28 d)', 0,  28,   40, 120, 30, 300);
select public.lab_seed_band('GLUC_POC', 'glucose', 'Neonate (0–28 d)', 0, 28, 40, 120, 30, 300);
-- Heart-independent: ESR is lower in children
select public.lab_seed_band('ESR', 'esr', 'Child (0–12 y)',      0,    4380, 0,   10);

drop function public.lab_seed_band(text, text, text, int, int, numeric, numeric, numeric, numeric);
