-- Migration: 20260911180000_fluid_products.sql
-- Description: The fluid formulary as master data.
--
-- Fluid therapy phase 2a offered a list of fluids built into the app
-- (FluidFormulary in Dart): changing a bag size, adding a fluid the pharmacy
-- stocks, or withdrawing one meant a new build. fluid_products holds that
-- list, edited from Settings like wards, theatres and clinics:
--   - one row per fluid, colloid or blood component: its class (FluidClass),
--     the blood component for blood, bag sizes or the volume of one unit,
--     albumin's concentration, HES flag, and electrolytes;
--   - is_active rather than deletion, so orders that named a withdrawn fluid
--     still find it; sort_order for the order it is offered in;
--   - history, a write-only inbox diverted to audit_events like the other
--     master data (divert_history_to_audit, 20260904210000);
--   - read by any active user, written with configure_facility.
-- Seeded with the phase 2a list, which stays in the app as the fallback
-- until the table has loaded.

create table if not exists public.fluid_products (
  id                    uuid primary key default gen_random_uuid(),
  name                  text not null,
  therapy_category      text not null default 'ivFluid',
  fluid_class           text not null,
  component             text,
  volumes_ml            numeric[] not null default '{}',
  concentration_percent numeric,
  is_hes                boolean not null default false,
  sodium_mmol_per_l     numeric,
  potassium_mmol_per_l  numeric,
  chloride_mmol_per_l   numeric,
  glucose_g_per_l       numeric,
  osmolarity            numeric,
  is_active             boolean not null default true,
  sort_order            int not null default 0,
  created_at            timestamptz not null default now(),
  history               jsonb not null default '[]'::jsonb,
  constraint fluid_products_name_check check (length(trim(name)) > 0),
  constraint fluid_products_therapy_check
    check (therapy_category in ('ivFluid', 'bloodProduct')
           and (therapy_category = 'bloodProduct') = (fluid_class = 'bloodComponent')),
  constraint fluid_products_class_check
    check (fluid_class in ('crystalloidIsotonic', 'crystalloidHypotonic', 'crystalloidHypertonic',
                           'dextrose', 'colloidSynthetic', 'albumin', 'bloodComponent',
                           'parenteralNutrition')),
  constraint fluid_products_component_check
    check ((fluid_class = 'bloodComponent') = (component is not null)
           and (component is null
                or component in ('prbc', 'wholeBlood', 'ffp', 'platelets', 'cryoprecipitate'))),
  constraint fluid_products_concentration_check
    check (concentration_percent is null or (concentration_percent > 0 and concentration_percent <= 100)),
  constraint fluid_products_volumes_check
    check (cardinality(volumes_ml) > 0 and 0 < all (volumes_ml))
);

create unique index if not exists fluid_products_name_uidx
  on public.fluid_products (lower(name));

comment on table public.fluid_products is
  'The fluid formulary: fluids, colloids and blood components offered when prescribing.';

alter table public.fluid_products enable row level security;

drop policy if exists fluid_products_select on public.fluid_products;
create policy fluid_products_select on public.fluid_products
  for select using (public.is_active_user());

drop policy if exists fluid_products_write on public.fluid_products;
create policy fluid_products_write on public.fluid_products for all
  using (public.has_permission('configure_facility'))
  with check (public.has_permission('configure_facility'));

drop trigger if exists fluid_products_divert_history on public.fluid_products;
create trigger fluid_products_divert_history
  before insert or update on public.fluid_products
  for each row execute function public.divert_history_to_audit();

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'fluid_products'
  ) then
    alter publication supabase_realtime add table public.fluid_products;
  end if;
exception when undefined_object then
  raise notice 'No supabase_realtime publication; fluid_products is not streamed.';
end $$;

insert into public.fluid_products
  (name, therapy_category, fluid_class, component, volumes_ml, concentration_percent, is_hes,
   sodium_mmol_per_l, potassium_mmol_per_l, chloride_mmol_per_l, glucose_g_per_l, osmolarity,
   sort_order)
values
  ('0.9% Sodium Chloride', 'ivFluid', 'crystalloidIsotonic', null, array[250, 500, 1000]::numeric[], null, false, 154, null, 154, null, 308, 10),
  ('Ringer''s Lactate (Hartmann''s)', 'ivFluid', 'crystalloidIsotonic', null, array[500, 1000]::numeric[], null, false, 131, 5, 111, null, 278, 20),
  ('Plasma-Lyte 148', 'ivFluid', 'crystalloidIsotonic', null, array[500, 1000]::numeric[], null, false, 140, 5, 98, null, 294, 30),
  ('0.45% Sodium Chloride', 'ivFluid', 'crystalloidHypotonic', null, array[500, 1000]::numeric[], null, false, 77, null, 77, null, 154, 40),
  ('0.45% Sodium Chloride + 5% Dextrose', 'ivFluid', 'crystalloidHypotonic', null, array[500, 1000]::numeric[], null, false, 77, null, 77, 50, 406, 50),
  ('0.18% Sodium Chloride + 4% Dextrose', 'ivFluid', 'crystalloidHypotonic', null, array[500, 1000]::numeric[], null, false, 31, null, 31, 40, 284, 60),
  ('5% Dextrose', 'ivFluid', 'dextrose', null, array[250, 500, 1000]::numeric[], null, false, null, null, null, 50, 278, 70),
  ('10% Dextrose', 'ivFluid', 'dextrose', null, array[250, 500]::numeric[], null, false, null, null, null, 100, 555, 80),
  ('3% Sodium Chloride', 'ivFluid', 'crystalloidHypertonic', null, array[250, 500]::numeric[], null, false, 513, null, 513, null, 1026, 90),
  ('Albumin 5%', 'ivFluid', 'albumin', null, array[250, 500]::numeric[], 5, false, null, null, null, null, null, 100),
  ('Albumin 20%', 'ivFluid', 'albumin', null, array[50, 100]::numeric[], 20, false, null, null, null, null, null, 110),
  ('Albumin 25%', 'ivFluid', 'albumin', null, array[50, 100]::numeric[], 25, false, null, null, null, null, null, 120),
  ('Gelatin 4% (Gelofusine)', 'ivFluid', 'colloidSynthetic', null, array[500]::numeric[], null, false, 154, null, 120, null, 274, 130),
  ('Hydroxyethyl Starch 6% (HES)', 'ivFluid', 'colloidSynthetic', null, array[500]::numeric[], null, true, 154, null, 154, null, 308, 140),
  ('Packed Red Blood Cells', 'bloodProduct', 'bloodComponent', 'prbc', array[280]::numeric[], null, false, null, null, null, null, null, 150),
  ('Whole Blood', 'bloodProduct', 'bloodComponent', 'wholeBlood', array[480]::numeric[], null, false, null, null, null, null, null, 160),
  ('Fresh Frozen Plasma', 'bloodProduct', 'bloodComponent', 'ffp', array[250]::numeric[], null, false, null, null, null, null, null, 170),
  ('Platelet Concentrate', 'bloodProduct', 'bloodComponent', 'platelets', array[250]::numeric[], null, false, null, null, null, null, null, 180),
  ('Cryoprecipitate', 'bloodProduct', 'bloodComponent', 'cryoprecipitate', array[15]::numeric[], null, false, null, null, null, null, null, 190)
on conflict ((lower(name))) do nothing;
