-- A medication order is administered unless it says otherwise.
--
-- order_kind is not null, default 'administered' (20260914000000), and the
-- app left the key out of an administered order's row so as to lean on that
-- default. A direct insert got it. But create_clinical_plan,
-- add_to_clinical_plan and modify_medication_order_atomic insert through
-- jsonb_populate_record(null::public.medication_orders, ...), which leaves a
-- key the json does not carry null rather than defaulted - so a medicine
-- given here, placed through a plan or the encounter's orders, failed with
-- "null value in column order_kind violates not-null constraint".
--
-- The app now always sends the kind; this keeps an older client, and any
-- other path that builds the row from json, working. The same was done for
-- plans.kind (20261103100000).

create or replace function public.medication_orders_default_kind()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.order_kind := coalesce(new.order_kind, 'administered');
  return new;
end;
$$;

comment on function public.medication_orders_default_kind() is
  'Before insert on medication_orders: an order without a kind is administered, '
  'as the column default says, for rows built by jsonb_populate_record.';

revoke execute on function public.medication_orders_default_kind() from public, anon;

drop trigger if exists medication_orders_default_kind on public.medication_orders;
create trigger medication_orders_default_kind
  before insert on public.medication_orders
  for each row execute function public.medication_orders_default_kind();
