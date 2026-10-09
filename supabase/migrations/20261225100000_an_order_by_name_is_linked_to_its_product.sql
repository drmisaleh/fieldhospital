-- An order prescribed by name is linked to its formulary product.
--
-- The witness check at administration (record_medication_administration,
-- record_infusion_event) and the chart's own reading both take a drug's
-- controlled and high-alert flags from the order's product. An order with no
-- product - "Heparin Infusion" from the order form's presets, whose name is
-- not the formulary's "Heparin", or a "Morphine" that matched both the
-- tablet and the injection - was charted by one nurse, no second check.
--
-- Before an order is saved without a product, its drug is found by name and
-- its product by route:
--   - the drug whose name is in the order's generic or medication name as
--     whole words ("Heparin" in "Heparin Infusion"); failing that, the drug
--     whose name before its comma is ("Insulin" of "Insulin, soluble" in
--     "Insulin Regular Infusion");
--   - of that drug's active products, the one given by the order's route.
-- Exactly one product: the order is linked to it. More than one and any of
-- them controlled or high-alert: the order is refused until a product is
-- picked, rather than saved without its witness. Otherwise the order is
-- saved by name, as before.
--
-- Blood products and IV fluids are not formulary drugs and are left alone.
-- Orders already saved are not touched.
--
-- DATABASE IMPACT
--   medication_orders  new BEFORE INSERT trigger, no schema change
--   data migration     none (existing orders keep their link or lack of one)
--   RLS / indexes      none

create or replace function public.medication_order_product_by_name(
  p_names text[], p_route text)
returns uuid[]
language sql
stable
set search_path = public
as $$
  with names as (
    select lower(btrim(n)) n
      from unnest(p_names) n
     where nullif(btrim(n), '') is not null
  ),
  drug_words as (
    select d.id,
           lower(btrim(d.name)) full_name,
           lower(btrim(split_part(d.name, ',', 1))) lead_name
      from public.drugs d
  ),
  by_full as (
    select distinct dw.id
      from drug_words dw, names
     where names.n ~ ('\m' || regexp_replace(dw.full_name, '([.*+?^${}()|\[\]\\])', '\\\1', 'g') || '\M')
  ),
  by_lead as (
    select distinct dw.id
      from drug_words dw, names
     where not exists (select 1 from by_full)
       and dw.lead_name <> ''
       and names.n ~ ('\m' || regexp_replace(dw.lead_name, '([.*+?^${}()|\[\]\\])', '\\\1', 'g') || '\M')
  )
  select coalesce(array_agg(p.id order by p.id), '{}')
    from public.drug_products p
   where p.is_active
     and p.drug_id in (select id from by_full union select id from by_lead)
     and upper(btrim(coalesce(p_route, ''))) = any (
           select upper(btrim(r)) from unnest(p.routes) r);
$$;

comment on function public.medication_order_product_by_name(text[], text) is
  'The active formulary products an order of these names given by this route can be: '
  'the drug named in it as whole words, then its product of that route.';

create or replace function public.medication_orders_link_product()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_ids uuid[];
  v_flagged boolean;
begin
  if new.drug_product_id is not null
     or coalesce(new.therapy_category, 'medication') in ('bloodProduct', 'ivFluid') then
    return new;
  end if;

  v_ids := public.medication_order_product_by_name(
    array[new.generic_name, new.medication_name], new.route);

  if cardinality(v_ids) = 1 then
    new.drug_product_id := v_ids[1];
  elsif cardinality(v_ids) > 1 then
    select bool_or(is_controlled or is_high_alert) into v_flagged
      from public.drug_products where id = any (v_ids);
    if v_flagged then
      raise exception '% % is more than one formulary product: pick the product, so its witness and checks come with it.',
          new.medication_name, new.route
        using errcode = 'P0001', hint = 'product_required';
    end if;
  end if;
  return new;
end;
$$;

-- "aa" so it runs before the allergy gate, which reads the product's
-- allergens, and before the rest of the insert triggers.
drop trigger if exists medication_orders_aa_link_product on public.medication_orders;
create trigger medication_orders_aa_link_product
  before insert on public.medication_orders
  for each row execute function public.medication_orders_link_product();

revoke execute on function public.medication_orders_link_product() from public, anon, authenticated;
revoke execute on function public.medication_order_product_by_name(text[], text) from public, anon;
