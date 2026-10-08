-- Every laboratory result is flagged by the server, numbers and answers
-- alike, and the screen's flag is not taken.
--
--   1. A test answered from a list - malaria RDT, HIV, HBsAg, a blood
--      culture's growth, a dipstick - was always "normal": evaluate_lab_flag
--      returned at once for a row with no number, so a positive malaria
--      film raised no flag and no critical alert. Each listed component now
--      says which of its answers are abnormal and which critical
--      (abnormal_options, critical_options), seeded below for the catalog's
--      own tests and edited with the rest of the catalog. A critical answer
--      is filed as critical_high, the one critical in lab_result_flag that
--      is not "low"; the app shows it as "Critical".
--   2. A number typed as "4,5", "<0.5" or ">500" reached the server with no
--      numeric_value and was filed unflagged. The server now reads the
--      number out of the text itself - a decimal comma, and for < or > the
--      bound, which is what is judged - so a glucose of ">500" is critical.
--   3. The flag sent from the screen is ignored, except for an outside
--      laboratory's unlisted test entered with no range, where the person
--      entering it is the only judge. A test the catalog does not know is
--      flagged abnormal for "positive", "reactive" or "detected".
--   4. The range the value was judged against is written back whenever a
--      catalog component judged it - the sex's or the adult one as well as
--      an age band's - so the report never shows one range beside a flag
--      worked out from another.

alter table public.lab_test_components
  add column if not exists abnormal_options text[] not null default '{}',
  add column if not exists critical_options text[] not null default '{}';

comment on column public.lab_test_components.abnormal_options is
  'For a component answered from options: the answers flagged abnormal.';
comment on column public.lab_test_components.critical_options is
  'For a component answered from options: the answers flagged critical (filed as critical_high), which raise the critical-result alert.';

-- 1. The catalog's own listed tests. Each list is cut to the component's own
-- options, so a site that renamed an answer keeps a list it can use.
create temporary table lab_answer_flags (test_name text, component_name text, abnormal text[], critical text[]) on commit drop;
insert into lab_answer_flags values
  (null, 'Anti-HCV',              array['Reactive'], '{}'),
  (null, 'HBsAg',                 array['Reactive'], '{}'),
  (null, 'HIV 1/2',               array['Reactive'], '{}'),
  (null, 'HIV 1/2 Antibody',      array['Reactive'], '{}'),
  (null, 'RPR / VDRL',            array['Reactive'], '{}'),
  (null, 'Syphilis',              array['Reactive'], '{}'),
  (null, 'Antibody Screen',       array['Positive'], '{}'),
  (null, 'DAT',                   array['Positive'], '{}'),
  (null, 'Sickling',              array['Positive'], '{}'),
  (null, 'Nitrite',               array['Positive'], '{}'),
  (null, 'G6PD Activity',         array['Deficient'], '{}'),
  (null, 'Gametocytes',           array['Present'], '{}'),
  (null, 'Acid-Fast Bacilli',     array['Scanty', '1+', '2+', '3+'], '{}'),
  (null, 'Bilirubin',             array['1+', '2+', '3+'], '{}'),
  (null, 'Blood',                 array['1+', '2+', '3+'], '{}'),
  (null, 'Ketones',               array['1+', '2+', '3+'], '{}'),
  (null, 'Leukocyte Esterase',    array['1+', '2+', '3+'], '{}'),
  (null, 'Glucose',               array['1+', '2+', '3+', '4+'], '{}'),
  (null, 'Protein',               array['1+', '2+', '3+', '4+'], '{}'),
  (null, 'Bacteria',              array['Moderate', 'Many'], '{}'),
  (null, 'MTB',                   array['Detected (very low)', 'Detected (low)', 'Detected (medium)', 'Detected (high)'], '{}'),
  (null, 'Rifampicin Resistance', array['Detected'], '{}'),
  (null, 'Compatibility',         '{}', array['Incompatible']),
  (null, 'Malaria RDT',           array['Pan-species (non-falciparum)'], array['P. falciparum', 'P. falciparum + Pan']),
  (null, 'Species',               array['P. vivax', 'P. ovale', 'P. malariae'], array['P. falciparum', 'Mixed']),
  ('Blood Culture & Sensitivity (Send-Out)', 'Growth', '{}', array['Growth']),
  ('CSF Culture & Sensitivity',              'Growth', '{}', array['Growth']),
  ('Wound Swab Culture & Sensitivity',       'Growth', array['Scanty', 'Moderate', 'Heavy'], '{}'),
  ('Urine Culture & Sensitivity',            'Colony Count', array['> 10⁵'], '{}'),
  ('CSF Analysis',                           'Appearance', array['Turbid', 'Bloody', 'Xanthochromic'], '{}'),
  ('Pleural / Ascitic Fluid Analysis',       'Appearance', array['Turbid', 'Bloody', 'Purulent', 'Chylous'], '{}');

update public.lab_test_components c
   set abnormal_options = array(select o from unnest(c.options) o where o = any (f.abnormal)),
       critical_options = array(select o from unnest(c.options) o where o = any (f.critical))
  from lab_answer_flags f, public.lab_tests t
 where t.id = c.lab_test_id
   and c.result_type = 'select'
   and c.name = f.component_name
   and (f.test_name is null or f.test_name = t.name)
   and cardinality(c.abnormal_options) = 0
   and cardinality(c.critical_options) = 0;

-- 2-4. The flag ------------------------------------------------------------------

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
  v_label     text;
  v_entered   public.lab_result_flag := new.flag;
  v_answer    text := lower(btrim(coalesce(new.text_value, '')));
  v_number    text[];
begin
  -- The server judges every value; what the screen said is not taken.
  new.flag := 'normal';

  if new.component_id is not null then
    select * into v_component from public.lab_test_components where id = new.component_id;
  end if;

  -- A number behind < or >, or with a decimal comma: the bound is judged.
  if new.numeric_value is null
     and (v_component.id is null or v_component.result_type = 'numeric') then
    v_number := regexp_match(new.text_value, '^\s*([<>]=?|≤|≥)?\s*(-?[0-9]+(?:[.,][0-9]+)?)\s*$');
    if v_number is not null then
      new.numeric_value := replace(v_number[2], ',', '.')::numeric;
    end if;
  end if;

  -- An answer, not a number.
  if new.numeric_value is null then
    if v_component.id is not null then
      if exists (select 1 from unnest(v_component.critical_options) o where lower(btrim(o)) = v_answer) then
        new.flag := 'critical_high';
      elsif exists (select 1 from unnest(v_component.abnormal_options) o where lower(btrim(o)) = v_answer) then
        new.flag := 'abnormal';
      end if;
    elsif coalesce(new.is_external, false) then
      new.flag := coalesce(v_entered, 'normal');
    elsif v_answer in ('positive', 'reactive', 'detected') then
      new.flag := 'abnormal';
    end if;
    return new;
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
    v_label := v_band.label;
  else
    v_clow  := v_component.critical_low;
    v_chigh := v_component.critical_high;
    if v_sex = 'male' and v_component.ref_male_low is not null and v_component.ref_male_high is not null then
      v_low   := v_component.ref_male_low;
      v_high  := v_component.ref_male_high;
      v_label := 'Male';
    elsif v_sex = 'female' and v_component.ref_female_low is not null and v_component.ref_female_high is not null then
      v_low   := v_component.ref_female_low;
      v_high  := v_component.ref_female_high;
      v_label := 'Female';
    else
      v_low  := coalesce(v_component.ref_range_low, new.ref_range_low);
      v_high := coalesce(v_component.ref_range_high, new.ref_range_high);
    end if;
  end if;

  -- Nothing to judge it against. An outside laboratory's unlisted test,
  -- entered without a range, keeps the flag it was entered with: the person
  -- entering it is the only judge there is.
  if v_low is null and v_high is null and v_clow is null and v_chigh is null then
    if coalesce(new.is_external, false) then
      new.flag := coalesce(v_entered, 'normal');
    end if;
    return new;
  end if;

  -- The range the result was judged against, so the report shows the one
  -- that applied and not another.
  if v_component.id is not null then
    new.ref_range_low  := v_low;
    new.ref_range_high := v_high;
    new.ref_range_text := case
      when v_label is not null
        then v_label || ': ' || coalesce(v_low::text, '') || ' - ' || coalesce(v_high::text, '')
      else coalesce(
        nullif(btrim(v_component.ref_range_text), ''),
        case when v_low is not null or v_high is not null
             then coalesce(v_low::text, '') || ' - ' || coalesce(v_high::text, '') end,
        new.ref_range_text)
    end;
  end if;

  if v_clow is not null and new.numeric_value <= v_clow then
    new.flag := 'critical_low';
  elsif v_chigh is not null and new.numeric_value >= v_chigh then
    new.flag := 'critical_high';
  else
    new.flag := case
      when v_low is not null and new.numeric_value < v_low then 'low'
      when v_high is not null and new.numeric_value > v_high then 'high'
      else 'normal'
    end::public.lab_result_flag;
  end if;
  return new;
end;
$$;
