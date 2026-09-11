-- Migration: 20260911230000_theatre_fluid_balance.sql
-- Description: Fluid therapy phase 5a - what theatre gave and lost reaches
-- the ward's fluid balance (docs/fluid-therapy-design.md §7.1).
--
-- 1. fluid_records.surgery_id: the surgical case a theatre entry came from.
-- 2. post_theatre_fluid_balance(surgery): posts the case's anaesthesia
--    totals as source 'theatre' entries - crystalloids and colloids as IV
--    fluid, blood products as blood, estimated blood loss and urine as
--    output - timed at the end of anaesthesia. It first cancels the case's
--    earlier theatre entries, so posting again never counts twice.
-- 3. When a surgery's status becomes 'completed' - the case is closed - its
--    totals are posted; if it leaves 'completed', they are taken back.
--    Closed cases can't be edited (an addendum corrects them), so the
--    totals at closure are the record.

alter table public.fluid_records
  add column if not exists surgery_id uuid references public.actions (id) on delete set null;

create index if not exists fluid_records_surgery_idx
  on public.fluid_records (surgery_id)
  where surgery_id is not null;

create or replace function public.post_theatre_fluid_balance(p_surgery_id uuid, p_post boolean default true)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rec   public.anesthesia_records%rowtype;
  v_at    timestamptz;
  v_by    text := auth.uid()::text;
  v_count integer := 0;
begin
  perform set_config('app.fluid_posting', 'on', true);

  update public.fluid_records
     set status = 'cancelled'
   where surgery_id = p_surgery_id
     and source = 'theatre'
     and status = 'active';

  if p_post then
    select * into v_rec from public.anesthesia_records
     where surgery_id = p_surgery_id
     order by updated_at desc
     limit 1;
    if found then
      v_at := coalesce(v_rec.anesthesia_end_time, v_rec.extubation_time, now());
      insert into public.fluid_records
        (patient_id, encounter_id, "timestamp", direction, category, volume, notes,
         recorded_by_id, status, source, fluid_class, surgery_id)
      select v_rec.patient_id, v_rec.encounter_id, v_at, t.direction, t.category, t.volume,
             'Theatre: ' || t.what, v_by, 'active', 'theatre', t.fluid_class, p_surgery_id
        from (values
          ('input',  'ivFluid',      v_rec.crystalloids_ml,         'crystalloids',         'crystalloidIsotonic'),
          ('input',  'ivFluid',      v_rec.colloids_ml,             'colloids',             null),
          ('input',  'bloodProduct', v_rec.blood_products_ml,       'blood products',       'bloodComponent'),
          ('output', 'other',        v_rec.estimated_blood_loss_ml, 'estimated blood loss', null),
          ('output', 'urine',        v_rec.urine_output_ml,         'urine',                null)
        ) as t(direction, category, volume, what, fluid_class)
       where t.volume > 0;
      get diagnostics v_count = row_count;
    end if;
  end if;

  perform set_config('app.fluid_posting', 'off', true);
  return v_count;
end;
$$;

comment on function public.post_theatre_fluid_balance(uuid, boolean) is
  'Posts (or, with p_post false, only withdraws) a surgical case''s anaesthesia fluid totals in the fluid balance.';

revoke execute on function public.post_theatre_fluid_balance(uuid, boolean) from public, anon;

create or replace function public.actions_sync_theatre_fluid_balance()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.category = 'surgery'
     and new.status is distinct from old.status
     and (new.status = 'completed' or old.status = 'completed') then
    perform public.post_theatre_fluid_balance(new.id, new.status = 'completed');
  end if;
  return null;
end;
$$;

drop trigger if exists actions_sync_theatre_fluid_balance on public.actions;
create trigger actions_sync_theatre_fluid_balance
  after update of status on public.actions
  for each row execute function public.actions_sync_theatre_fluid_balance();
