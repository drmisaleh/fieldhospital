-- Migration: 20260911220000_albumin_batch.sql
-- Description: Fluid therapy phase 4b - albumin is given with its batch
-- (docs/fluid-therapy-design.md §5.3).
--
-- Albumin is a plasma derivative: a recall is traced by batch, so every
-- dose given records the batch it came from. A MAR record that gives an
-- albumin order (fluid_profile.fluidClass 'albumin') - given or delayed,
-- other than a bolus's completion, which follows its start - is refused
-- without lot_number. A second nurse is optional (ward policy), so nothing
-- is enforced for witness_id.
--
-- Massive transfusion packs (also phase 4b) need no schema change: each
-- pack's orders carry fluid_profile.blood.mtpPack, the pack number.

create or replace function public.medication_administration_require_albumin_batch()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.status::text in ('given', 'delayed')
     and coalesce(new.event_type, '') <> 'bolusComplete'
     and nullif(trim(coalesce(new.lot_number, '')), '') is null
     and exists (
       select 1 from public.medication_orders o
        where o.id = new.medication_order_id
          and coalesce(o.therapy_category, 'medication') <> 'medication'
          and o.fluid_profile ->> 'fluidClass' = 'albumin'
     ) then
    raise exception 'Record the albumin''s batch number when giving it.'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

drop trigger if exists medication_administration_require_albumin_batch on public.medication_administration;
create trigger medication_administration_require_albumin_batch
  before insert on public.medication_administration
  for each row execute function public.medication_administration_require_albumin_batch();
