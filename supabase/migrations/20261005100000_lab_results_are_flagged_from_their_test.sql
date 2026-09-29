-- Migration: 20261005100000_lab_results_are_flagged_from_their_test.sql
-- Description: A numeric lab result can be saved, and is flagged against the
--              test it belongs to.
--
-- evaluate_lab_flag (20260918000000) read new.critical_low and
-- new.critical_high, which are columns of lab_test_components, not of
-- lab_results. Every numeric result therefore failed on insert with
-- 'record "new" has no field "critical_low"', and the lab form, which
-- swallowed the error, reported the save as done. No structured, flagged
-- result has been stored since the table was made; the values survived only
-- as text on the order.
--
-- The flag is now worked out as the lab form works it out
-- (LabTestComponent.evaluateFlag), from the result's component and the
-- patient's sex, and the server's answer is the one kept:
--   1. panic limits: at or below critical_low, at or above critical_high;
--   2. the patient's sex's range, where the component has one;
--   3. otherwise the standard range - the component's, or the one saved on
--      the result when it has no component.
-- A result with no number (a text or option result) keeps the flag it was
-- entered with.

create or replace function public.evaluate_lab_flag()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_component public.lab_test_components;
  v_sex       text;
  v_low       numeric;
  v_high      numeric;
begin
  if new.numeric_value is null then
    return new;
  end if;

  if new.component_id is not null then
    select * into v_component from public.lab_test_components where id = new.component_id;
  end if;

  if v_component.critical_low is not null and new.numeric_value <= v_component.critical_low then
    new.flag := 'critical_low';
    return new;
  end if;
  if v_component.critical_high is not null and new.numeric_value >= v_component.critical_high then
    new.flag := 'critical_high';
    return new;
  end if;

  select gender::text into v_sex from public.patients where id = new.patient_id;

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

  new.flag := case
    when v_low is not null and new.numeric_value < v_low then 'low'
    when v_high is not null and new.numeric_value > v_high then 'high'
    else 'normal'
  end::public.lab_result_flag;
  return new;
end;
$$;

comment on function public.evaluate_lab_flag() is
  'Flags a numeric lab result against its component''s panic limits and the '
  'patient''s sex''s reference range, as LabTestComponent.evaluateFlag does.';

-- The trigger itself is unchanged (20260918000000); recreated so this file
-- stands on its own.
drop trigger if exists trg_eval_lab_flag on public.lab_results;
create trigger trg_eval_lab_flag
  before insert or update on public.lab_results
  for each row execute function public.evaluate_lab_flag();
