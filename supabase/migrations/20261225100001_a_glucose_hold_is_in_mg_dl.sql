-- A blood glucose hold parameter is in mg/dL.
--
-- record_medication_administration compares an order's hold parameters
-- with the patient's latest vitals number to number. Blood glucose is
-- recorded in mg/dL (vitals.blood_glucose_level, the vitals form, the lab
-- catalogue), but the order form labelled the hold mmol/L: "hold insulin if
-- glucose < 4" was compared with a reading of 54 and never met.
--
-- The form now says mg/dL. An order whose glucose hold is under 36 - a
-- mmol/L figure, 2 mmol/L being 36 mg/dL - or over 600 is refused, so a
-- client still showing mmol/L cannot save one that would never fire.
--
-- DATABASE IMPACT
--   medication_orders  new BEFORE INSERT OR UPDATE OF schedule trigger
--   data migration     none (no order holds on glucose)
--   RLS / indexes      none

create or replace function public.medication_orders_glucose_hold_in_mg_dl()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_param jsonb;
  v_value numeric;
begin
  if jsonb_typeof(new.schedule -> 'holdParameters') is distinct from 'array' then
    return new;
  end if;
  for v_param in select * from jsonb_array_elements(new.schedule -> 'holdParameters')
  loop
    continue when v_param ->> 'vital' is distinct from 'glucose';
    v_value := (v_param ->> 'value')::numeric;
    if v_value < 36 then
      raise exception 'Blood glucose hold parameters are in mg/dL: % mmol/L is % mg/dL.',
          trim_scale(v_value), round(v_value * 18)
        using errcode = 'P0001', hint = 'glucose_hold_unit';
    elsif v_value > 600 then
      raise exception 'A blood glucose hold parameter is between 36 and 600 mg/dL.'
        using errcode = 'P0001', hint = 'glucose_hold_unit';
    end if;
  end loop;
  return new;
end;
$$;

drop trigger if exists medication_orders_glucose_hold_in_mg_dl on public.medication_orders;
create trigger medication_orders_glucose_hold_in_mg_dl
  before insert or update of schedule on public.medication_orders
  for each row execute function public.medication_orders_glucose_hold_in_mg_dl();

revoke execute on function public.medication_orders_glucose_hold_in_mg_dl() from public, anon, authenticated;
