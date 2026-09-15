-- Migration: 20260915400000_ward_stock_by_ward_id.sql
-- Description: administer_medication_stock finds the patient's ward by
-- encounters.ward_id (20260915300000) instead of the raw ward_number.
--
-- Ward stock lives at 'ward:<ward id>', but a disposition writes the ward's
-- name into ward_number, so for those patients the shelf was never found and
-- every dose was refused. ward_id is that same ward resolved to its id; the
-- raw ward_number stays the fallback for a row the resolver could not match.
-- Otherwise unchanged from 20260915100000.

create or replace function public.administer_medication_stock(
  p_encounter_id    uuid,
  p_drug_product_id uuid,
  p_units           numeric,
  p_reference_id    uuid default null,
  p_witness_id      uuid default null,
  p_performed_by    text default null,
  p_performed_by_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ward    text;
  v_item    public.stock_items;
  v_left    numeric;
  v_take    numeric;
  v_witness text;
  v_name    text;
  v_uid     uuid := auth.uid();
begin
  if not public.has_permission('administer_medication') then
    raise exception 'You do not have permission to administer medication.' using errcode = '42501';
  end if;
  if p_units is null or p_units <= 0 then
    raise exception 'Nothing to take off the ward''s stock.' using errcode = '22023';
  end if;
  select coalesce(ward_id::text, ward_number) into v_ward
    from public.encounters where id = p_encounter_id;
  if not found then
    raise exception 'Encounter % was not found.', p_encounter_id using errcode = 'P0002';
  end if;
  if v_ward is null or trim(v_ward) = '' then
    raise exception 'This patient is not on a ward, so ward stock was not changed.'
      using errcode = 'P0001';
  end if;

  -- What the ward actually holds, before anything is written.
  if coalesce((select sum(quantity_on_hand)
                 from public.stock_items
                where drug_product_id = p_drug_product_id
                  and lower(trim(location)) = 'ward:' || lower(trim(v_ward))
                  and quantity_on_hand > 0
                  and (expiry_date is null or expiry_date >= current_date)), 0) < p_units then
    raise exception 'The ward holds less than % of that product in date.', trim_scale(p_units)
      using errcode = 'P0001';
  end if;

  v_left := p_units;
  v_witness := public.pharmacy_check_witness(p_drug_product_id, p_witness_id);
  select name into v_name from public.profiles where id = v_uid;
  v_name := coalesce(nullif(trim(coalesce(p_performed_by, '')), ''), v_name, 'Ward');

  while v_left > 0 loop
    select * into v_item from public.stock_items
     where drug_product_id = p_drug_product_id
       and lower(trim(location)) = 'ward:' || lower(trim(v_ward))
       and quantity_on_hand > 0
       and (expiry_date is null or expiry_date >= current_date)
     order by expiry_date nulls last, batch_number
     limit 1
     for update;
    v_take := least(v_left, v_item.quantity_on_hand);

    insert into public.stock_movements
      (stock_item_id, kind, quantity, reference_id, performed_by, performed_by_id, reason, witness_id, witness_name)
    values
      (v_item.id, 'administer', -v_take, p_reference_id, v_name,
       coalesce(p_performed_by_id, v_uid), 'Given to a patient',
       case when v_witness is null then null else p_witness_id end, v_witness);

    v_left := v_left - v_take;
  end loop;
end;
$$;

grant execute on function public.administer_medication_stock(uuid, uuid, numeric, uuid, uuid, text, uuid) to authenticated;
