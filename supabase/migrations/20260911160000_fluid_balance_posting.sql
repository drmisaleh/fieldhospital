-- Migration: 20260911160000_fluid_balance_posting.sql
-- Description: Fluid therapy phase 1 - tell fluids from drugs on the order,
-- structure the MAR, and post what the MAR gives to the fluid balance.
--
-- The fluid balance was filled in by hand. A litre of saline on the MAR, a
-- maintenance drip, a unit of blood - none reached fluid_records unless a
-- nurse typed it in again, and nothing tied the two together. Nothing on an
-- order said whether it was a fluid at all.
--
-- This migration:
--   1. Adds therapy_category (medication / ivFluid / bloodProduct),
--      fluid_profile (why and what: FluidProfile in Dart) and
--      diluent_volume_ml (the fluid a drug is given in) to medication_orders.
--   2. Adds structured infusion columns to medication_administration -
--      event_type, rate_ml_per_hr, volume_ml, bag_volume_ml, lot_number,
--      blood_unit_number, line_site, device - in place of the notes string.
--   3. Links fluid_records to what posted them: medication_order_id,
--      medication_administration_id (one entry per MAR record at most),
--      source, fluid_class, and covers_from..covers_to for the span of an
--      infusion an entry counts. An exclusion constraint forbids two active
--      entries counting the same minutes of one order's infusion.
--   4. Posts to the balance:
--      - a given one-off or scheduled dose, by trigger on the MAR insert: a
--        fluid or blood dose in mL, or a drug's diluent;
--      - a continuous infusion, in record_infusion_event (now also counting
--        from where the hourly job left off) and in
--        accrue_running_infusions(), run hourly by pg_cron where available;
--      - a MAR status amendment cancels or restores the entry it posted.
--      Posted entries can't be edited or deleted by hand; they are corrected
--      on the MAR.
--   5. Backfills existing fluid and blood orders by name.
--
-- The same rules are in Dart (FluidPosting, MedicationInfusionState) for the
-- mock. See docs/fluid-therapy-design.md §7.

-- ---------------------------------------------------------------------------
-- 1. Orders.
--    therapy_category is nullable (null reads as medication) so an older
--    client's jsonb_populate_record insert, which leaves an absent column
--    null rather than defaulted, still succeeds.
-- ---------------------------------------------------------------------------
alter table public.medication_orders
  add column if not exists therapy_category  text default 'medication',
  add column if not exists fluid_profile     jsonb,
  add column if not exists diluent_volume_ml numeric;

do $$
begin
  alter table public.medication_orders
    add constraint medication_orders_therapy_category_check
    check (therapy_category is null
           or therapy_category in ('medication', 'ivFluid', 'bloodProduct'));
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table public.medication_orders
    add constraint medication_orders_diluent_volume_check
    check (diluent_volume_ml is null or diluent_volume_ml > 0);
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table public.medication_orders
    add constraint medication_orders_fluid_profile_check
    check (
      (coalesce(therapy_category, 'medication') = 'medication' and fluid_profile is null)
      or (coalesce(therapy_category, 'medication') <> 'medication'
          and fluid_profile ->> 'purpose' in (
                'maintenance', 'bolus', 'replacement', 'deficit', 'linePatency',
                'volumeExpansion', 'transfusion', 'nutrition')
          and fluid_profile ->> 'fluidClass' in (
                'crystalloidIsotonic', 'crystalloidHypotonic', 'crystalloidHypertonic',
                'dextrose', 'colloidSynthetic', 'albumin', 'bloodComponent',
                'parenteralNutrition'))
    );
exception when duplicate_object then null;
end $$;

-- ---------------------------------------------------------------------------
-- 2. MAR.
-- ---------------------------------------------------------------------------
alter table public.medication_administration
  add column if not exists event_type        text,
  add column if not exists rate_ml_per_hr    numeric,
  add column if not exists volume_ml         numeric,
  add column if not exists bag_volume_ml     numeric,
  add column if not exists lot_number        text,
  add column if not exists blood_unit_number text,
  add column if not exists line_site         text,
  add column if not exists device            text;

do $$
begin
  alter table public.medication_administration
    add constraint medication_administration_event_type_check
    check (event_type is null or event_type in (
      'start', 'titrate', 'bagChange', 'pause', 'resume', 'stop',
      'bolusStart', 'bolusComplete', 'volumeCheck',
      'transfusionStart', 'transfusionComplete', 'reaction'));
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table public.medication_administration
    add constraint medication_administration_volume_check
    check (volume_ml is null or volume_ml > 0);
exception when duplicate_object then null;
end $$;

-- ---------------------------------------------------------------------------
-- 3. Fluid records.
-- ---------------------------------------------------------------------------
create extension if not exists btree_gist;

alter table public.fluid_records
  add column if not exists medication_order_id          uuid references public.medication_orders (id),
  add column if not exists medication_administration_id uuid references public.medication_administration (id),
  add column if not exists source                       text not null default 'manual',
  add column if not exists fluid_class                  text,
  add column if not exists covers_from                  timestamptz,
  add column if not exists covers_to                    timestamptz;

do $$
begin
  alter table public.fluid_records
    add constraint fluid_records_source_check
    check (source in ('manual', 'mar', 'infusion', 'transfusion', 'theatre'));
exception when duplicate_object then null;
end $$;

do $$
begin
  alter table public.fluid_records
    add constraint fluid_records_covers_check
    check ((covers_from is null) = (covers_to is null)
           and (covers_from is null or covers_from < covers_to));
exception when duplicate_object then null;
end $$;

create unique index if not exists fluid_records_administration_uidx
  on public.fluid_records (medication_administration_id)
  where medication_administration_id is not null;

create index if not exists fluid_records_medication_order_idx
  on public.fluid_records (medication_order_id)
  where medication_order_id is not null;

do $$
begin
  alter table public.fluid_records
    add constraint fluid_records_no_overlapping_counts
    exclude using gist (
      medication_order_id with =,
      tstzrange(covers_from, covers_to) with &&
    ) where (status = 'active' and covers_from is not null);
exception when duplicate_object then null;
end $$;

-- Posted entries are the MAR's: only the posting functions below, which set
-- app.fluid_posting for their own statements, write them.
create or replace function public.fluid_records_guard_posted()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if coalesce(current_setting('app.fluid_posting', true), '') = 'on' then
    return coalesce(new, old);
  end if;
  if tg_op in ('UPDATE', 'DELETE') and old.source <> 'manual' then
    raise exception 'This fluid entry was recorded from the MAR. Correct the MAR entry instead.'
      using errcode = '42501';
  end if;
  if tg_op in ('INSERT', 'UPDATE')
     and (new.source <> 'manual'
          or new.medication_order_id is not null
          or new.medication_administration_id is not null
          or new.covers_from is not null) then
    raise exception 'Fluid entries from the MAR are recorded by the MAR, not entered by hand.'
      using errcode = '42501';
  end if;
  return coalesce(new, old);
end;
$$;

drop trigger if exists fluid_records_guard_posted on public.fluid_records;
create trigger fluid_records_guard_posted
  before insert or update or delete on public.fluid_records
  for each row execute function public.fluid_records_guard_posted();

-- ---------------------------------------------------------------------------
-- 4. Posting.
-- ---------------------------------------------------------------------------

-- The balance category an order's volume is charted under
-- (FluidPosting.categoryFor).
create or replace function public.fluid_balance_category(p_order public.medication_orders)
returns public.fluid_category
language sql
stable
set search_path = public
as $$
  select (case coalesce(p_order.therapy_category, 'medication')
            when 'bloodProduct' then 'bloodProduct'
            when 'ivFluid' then
              case when p_order.fluid_profile ->> 'fluidClass' = 'parenteralNutrition'
                   then 'parenteralNutrition' else 'ivFluid' end
            else 'medicationFluid'
          end)::public.fluid_category
$$;

-- The volume a given one-off or scheduled dose puts in, or null
-- (FluidPosting.discreteVolumeMl). Continuous infusions are counted by
-- record_infusion_event and accrue_running_infusions instead.
create or replace function public.discrete_dose_volume_ml(
  p_order public.medication_orders,
  p_admin public.medication_administration
)
returns numeric
language plpgsql
stable
set search_path = public
as $$
declare
  v_volume numeric := p_admin.volume_ml;
  v_amount text;
begin
  if coalesce(p_order.schedule ->> 'kind', '') = 'continuous'
     or p_admin.status::text not in ('given', 'delayed') then
    return null;
  end if;
  if v_volume is null then
    if coalesce(p_order.therapy_category, 'medication') <> 'medication' then
      if lower(trim(coalesce(p_admin.administered_dose_unit, p_order.unit))) = 'ml' then
        v_amount := trim(coalesce(p_admin.dose_given, p_order.dose));
        if v_amount ~ '^[0-9]+(\.[0-9]+)?$' then
          v_volume := v_amount::numeric;
        end if;
      end if;
    else
      v_volume := p_order.diluent_volume_ml;
    end if;
  end if;
  return case when v_volume > 0 then v_volume end;
end;
$$;

-- Posts a given dose's volume, once. Security definer: the MAR write may be
-- by a role without record_fluids (a pharmacist administers but doesn't
-- chart fluids), and the entry is part of that write.
create or replace function public.post_discrete_administration(
  p_admin public.medication_administration
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order  public.medication_orders%rowtype;
  v_volume numeric;
begin
  select * into v_order from public.medication_orders where id = p_admin.medication_order_id;
  if not found then
    return;
  end if;
  v_volume := public.discrete_dose_volume_ml(v_order, p_admin);
  if v_volume is null then
    return;
  end if;

  perform set_config('app.fluid_posting', 'on', true);
  insert into public.fluid_records
    (patient_id, encounter_id, "timestamp", direction, category, volume, notes,
     recorded_by_id, status, medication_order_id, medication_administration_id,
     source, fluid_class)
  values (
    p_admin.patient_id,
    p_admin.encounter_id,
    coalesce(p_admin.administered_time, now()),
    'input',
    public.fluid_balance_category(v_order),
    v_volume,
    v_order.medication_name
      || case when coalesce(v_order.therapy_category, 'medication') = 'medication'
              then ' (diluent)' else '' end,
    p_admin.administered_by_id,
    'active',
    v_order.id,
    p_admin.id,
    case when v_order.therapy_category = 'bloodProduct' then 'transfusion' else 'mar' end,
    v_order.fluid_profile ->> 'fluidClass'
  )
  on conflict (medication_administration_id) where medication_administration_id is not null
  do nothing;
  perform set_config('app.fluid_posting', 'off', true);
end;
$$;

revoke execute on function public.post_discrete_administration(public.medication_administration)
  from public, anon, authenticated;

-- A given dose's MAR record carries its volume.
create or replace function public.medication_administration_fill_volume()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order public.medication_orders%rowtype;
begin
  if new.volume_ml is null then
    select * into v_order from public.medication_orders where id = new.medication_order_id;
    if found then
      new.volume_ml := public.discrete_dose_volume_ml(v_order, new);
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists medication_administration_fill_volume on public.medication_administration;
create trigger medication_administration_fill_volume
  before insert on public.medication_administration
  for each row execute function public.medication_administration_fill_volume();

create or replace function public.medication_administration_post_fluid()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.post_discrete_administration(new);
  return null;
end;
$$;

drop trigger if exists medication_administration_post_fluid on public.medication_administration;
create trigger medication_administration_post_fluid
  after insert on public.medication_administration
  for each row execute function public.medication_administration_post_fluid();

-- An amendment that stops a dose counting cancels its entry; one that makes
-- it count again restores it, or posts it if it never was.
create or replace function public.medication_administration_sync_fluid()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rows int;
begin
  if new.status is not distinct from old.status then
    return null;
  end if;
  perform set_config('app.fluid_posting', 'on', true);
  update public.fluid_records
     set status = (case when new.status::text in ('given', 'delayed')
                        then 'active' else 'cancelled' end)::public.fluid_record_status
   where medication_administration_id = new.id;
  get diagnostics v_rows = row_count;
  perform set_config('app.fluid_posting', 'off', true);
  if v_rows = 0 and new.status::text in ('given', 'delayed') then
    perform public.post_discrete_administration(new);
  end if;
  return null;
end;
$$;

drop trigger if exists medication_administration_sync_fluid on public.medication_administration;
create trigger medication_administration_sync_fluid
  after update of status on public.medication_administration
  for each row execute function public.medication_administration_sync_fluid();

-- record_infusion_event, as in 20260911150000, now also:
--   - counting from where the hourly job left off (infusion_state.accruedUntil)
--     rather than from when the run began, so no minute is counted twice;
--   - for an event charted late, timed before the hourly count, taking back
--     what that count booked past the event (MedicationInfusionState
--     .volumeSinceCounted is then negative);
--   - writing the volume onto the MAR record and posting it to the balance,
--     covering the span it counts.
create or replace function public.record_infusion_event(
  p_order_id          uuid,
  p_event_time        timestamptz,
  p_required_statuses text[],
  p_next_status       text,
  p_next_state        jsonb,
  p_administration    jsonb,
  p_action            jsonb,
  p_stop              jsonb default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid      text := auth.uid()::text;
  v_order    public.medication_orders%rowtype;
  v_state    jsonb;
  v_since    timestamptz;
  v_accrued  timestamptz;
  v_from     timestamptz;
  v_rate     numeric;
  v_total    numeric;
  v_volume   numeric;
  v_running  boolean := (p_next_state ->> 'status') = 'running';
  v_stop     boolean := jsonb_typeof(p_stop) = 'object';
  v_admin_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Recording an infusion event requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('administer_medication') then
    raise exception 'Recording an infusion event requires the administer_medication permission.'
      using errcode = '42501';
  end if;

  -- What an infusion event may do, and nothing else.
  if p_next_status is null
     or p_next_status not in ('active', 'onHold', 'discontinued')
     or coalesce(p_next_state ->> 'status', '') not in ('running', 'paused', 'stopped')
     or coalesce(p_administration ->> 'status', '') not in ('given', 'held')
     or coalesce(p_action ->> 'action_type', '') not in ('start', 'adjust', 'hold', 'resume', 'stop') then
    raise exception 'Not an infusion event: an infusion can only be left running, paused or stopped.'
      using errcode = '22023';
  end if;

  select * into v_order from public.medication_orders
   where id = p_order_id
     for update;
  if not found then
    raise exception 'Medication order % no longer exists.', p_order_id
      using errcode = 'P0002';
  end if;
  if coalesce(v_order.schedule ->> 'kind', '') <> 'continuous' then
    raise exception 'Medication order % is not a continuous infusion.', p_order_id
      using errcode = '22023';
  end if;
  if v_order.status::text in ('discontinued', 'completed', 'cancelled') then
    raise exception 'This infusion order has ended (%), so no further infusion events can be recorded on it.',
      initcap(v_order.status::text)
      using errcode = '22023';
  end if;
  if coalesce(cardinality(p_required_statuses), 0) > 0
     and not (v_order.status::text = any(p_required_statuses)) then
    raise exception
      'Medication order status changed to % before this action could be applied — action not applied. Refresh and try again.',
      case v_order.status::text when 'onHold' then 'On Hold' else initcap(v_order.status::text) end
      using errcode = '40001';
  end if;

  -- 1. The volume run in since it was last counted.
  v_state   := coalesce(v_order.infusion_state, '{}'::jsonb);
  v_total   := nullif(v_state ->> 'totalVolumeInfusedMl', '')::numeric;
  v_since   := nullif(v_state ->> 'runningSince', '')::timestamptz;
  v_accrued := nullif(v_state ->> 'accruedUntil', '')::timestamptz;
  v_rate    := nullif(v_state ->> 'rateMlPerHr', '')::numeric;
  v_from    := greatest(v_since, coalesce(v_accrued, v_since));
  if v_state ->> 'status' = 'running' and v_since is not null and v_rate is not null then
    if p_event_time < v_since then
      raise exception
        'This event is timed before the infusion''s current run started — check the event time.'
        using errcode = '22023';
    end if;
    v_volume := v_rate * extract(epoch from (p_event_time - v_from)) / 3600.0;
    v_total  := coalesce(v_total, 0) + v_volume;

    if v_volume < 0 then
      -- Charted late: the hourly count ran past this event. Take back what
      -- it booked after the event.
      perform set_config('app.fluid_posting', 'on', true);
      update public.fluid_records
         set status = 'cancelled'
       where medication_order_id = v_order.id
         and medication_administration_id is null
         and status = 'active'
         and covers_from >= p_event_time;
      update public.fluid_records
         set volume    = volume * extract(epoch from (p_event_time - covers_from))
                                / extract(epoch from (covers_to - covers_from)),
             covers_to = p_event_time
       where medication_order_id = v_order.id
         and medication_administration_id is null
         and status = 'active'
         and covers_from < p_event_time
         and covers_to > p_event_time;
      perform set_config('app.fluid_posting', 'off', true);
    end if;
  end if;

  -- 2. The order's next state. Every event counts the run to its own time,
  --    so accruedUntil starts over.
  update public.medication_orders
     set status             = p_next_status::public.medication_order_status,
         infusion_state     = jsonb_build_object(
                                'currentRate',          p_next_state -> 'currentRate',
                                'status',               p_next_state -> 'status',
                                'pausedAtRate',         p_next_state -> 'pausedAtRate',
                                'totalVolumeInfusedMl', to_jsonb(v_total),
                                'rateMlPerHr',          case when v_running then p_next_state -> 'rateMlPerHr' end,
                                'runningSince',         case when v_running then to_jsonb(p_event_time) end,
                                'accruedUntil',         null
                              ),
         stop_at            = case when v_stop then p_event_time else stop_at end,
         discontinued_at    = case when v_stop then p_event_time else discontinued_at end,
         discontinued_by    = case when v_stop then p_stop ->> 'discontinued_by' else discontinued_by end,
         discontinued_by_id = case when v_stop then p_stop ->> 'discontinued_by_id' else discontinued_by_id end,
         discontinue_reason = case when v_stop then p_stop ->> 'discontinue_reason' else discontinue_reason end,
         updated_at         = now()
   where id = v_order.id;

  -- 3. The MAR record and the trail entry. jsonb_populate_record leaves an
  --    absent column null rather than defaulted, so the defaults that matter
  --    are set here, and whose record it is comes from the order.
  insert into public.medication_administration
  select * from jsonb_populate_record(
    null::public.medication_administration,
    p_administration || jsonb_build_object(
      'id',                  gen_random_uuid(),
      'medication_order_id', v_order.id,
      'patient_id',          v_order.patient_id,
      'encounter_id',        v_order.encounter_id,
      'medication_name',     v_order.medication_name,
      'administered_time',   coalesce(nullif(p_administration -> 'administered_time', 'null'::jsonb),
                                      to_jsonb(p_event_time)),
      'administered_by_id',  coalesce(nullif(p_administration ->> 'administered_by_id', ''), v_uid),
      'volume_ml',           case when v_volume > 0 then v_volume end,
      'is_amended',          false,
      'amended_by_id',       null,
      'amendment_reason',    null,
      'amended_at',          null,
      'created_at',          now()
    )
  )
  returning id into v_admin_id;

  insert into public.medication_order_actions
  select * from jsonb_populate_record(
    null::public.medication_order_actions,
    p_action || jsonb_build_object(
      'id',                  gen_random_uuid(),
      'medication_order_id', v_order.id,
      'medication_name',     v_order.medication_name,
      'performed_by_id',     coalesce(nullif(p_action ->> 'performed_by_id', ''), v_uid),
      'performed_at',        coalesce(nullif(p_action -> 'performed_at', 'null'::jsonb),
                                      to_jsonb(p_event_time)),
      'plan_id',             null
    )
  );

  -- 4. The volume, to the fluid balance.
  if v_volume > 0 then
    perform set_config('app.fluid_posting', 'on', true);
    insert into public.fluid_records
      (patient_id, encounter_id, "timestamp", direction, category, volume, notes,
       recorded_by_id, status, medication_order_id, medication_administration_id,
       source, fluid_class, covers_from, covers_to)
    values (
      v_order.patient_id,
      v_order.encounter_id,
      p_event_time,
      'input',
      public.fluid_balance_category(v_order),
      v_volume,
      v_order.medication_name,
      coalesce(nullif(p_administration ->> 'administered_by_id', ''), v_uid),
      'active',
      v_order.id,
      v_admin_id,
      case when v_order.therapy_category = 'bloodProduct' then 'transfusion' else 'infusion' end,
      v_order.fluid_profile ->> 'fluidClass',
      v_from,
      p_event_time
    );
    perform set_config('app.fluid_posting', 'off', true);
  end if;

  return v_admin_id;
end;
$$;

comment on function public.record_infusion_event(uuid, timestamptz, text[], text, jsonb, jsonb, jsonb, jsonb) is
  'Records one continuous-infusion event in one transaction: checks the '
  'order, counts the volume run in since it was last counted, moves the '
  'order to its next state, writes the MAR record and the trail entry, and '
  'posts the volume to the fluid balance.';

revoke execute on function public.record_infusion_event(uuid, timestamptz, text[], text, jsonb, jsonb, jsonb, jsonb)
  from public, anon;
grant execute on function public.record_infusion_event(uuid, timestamptz, text[], text, jsonb, jsonb, jsonb, jsonb)
  to authenticated;

-- Counts every running infusion up to p_until and posts it to the balance,
-- so a bag with no events still shows. Run hourly (below); not callable by
-- clients.
create or replace function public.accrue_running_infusions(p_until timestamptz default now())
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_order   public.medication_orders%rowtype;
  v_state   jsonb;
  v_since   timestamptz;
  v_accrued timestamptz;
  v_from    timestamptz;
  v_rate    numeric;
  v_volume  numeric;
  v_count   integer := 0;
begin
  perform set_config('app.fluid_posting', 'on', true);
  for v_order in
    select * from public.medication_orders
     where status = 'active'
       and schedule ->> 'kind' = 'continuous'
       and infusion_state ->> 'status' = 'running'
       for update skip locked
  loop
    v_state   := v_order.infusion_state;
    v_since   := nullif(v_state ->> 'runningSince', '')::timestamptz;
    v_rate    := nullif(v_state ->> 'rateMlPerHr', '')::numeric;
    continue when v_since is null or v_rate is null;
    v_accrued := nullif(v_state ->> 'accruedUntil', '')::timestamptz;
    v_from    := greatest(v_since, coalesce(v_accrued, v_since));
    continue when p_until <= v_from;
    v_volume  := v_rate * extract(epoch from (p_until - v_from)) / 3600.0;
    continue when v_volume <= 0;

    insert into public.fluid_records
      (patient_id, encounter_id, "timestamp", direction, category, volume, notes,
       status, medication_order_id, source, fluid_class, covers_from, covers_to)
    values (
      v_order.patient_id,
      v_order.encounter_id,
      p_until,
      'input',
      public.fluid_balance_category(v_order),
      v_volume,
      v_order.medication_name,
      'active',
      v_order.id,
      case when v_order.therapy_category = 'bloodProduct' then 'transfusion' else 'infusion' end,
      v_order.fluid_profile ->> 'fluidClass',
      v_from,
      p_until
    );

    update public.medication_orders
       set infusion_state = v_state || jsonb_build_object(
             'accruedUntil',         to_jsonb(p_until),
             'totalVolumeInfusedMl', to_jsonb(
               coalesce(nullif(v_state ->> 'totalVolumeInfusedMl', '')::numeric, 0) + v_volume))
     where id = v_order.id;
    v_count := v_count + 1;
  end loop;
  perform set_config('app.fluid_posting', 'off', true);
  return v_count;
end;
$$;

comment on function public.accrue_running_infusions(timestamptz) is
  'Counts every running infusion up to p_until into its total and the fluid '
  'balance. Scheduled hourly as fluid-infusion-accrual.';

revoke execute on function public.accrue_running_infusions(timestamptz)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Scheduling. Guarded end to end, as in 20260908190000: without pg_cron the
-- function stays installed and can be scheduled later; the balance screen
-- still shows running infusions as provisional rows.
-- ---------------------------------------------------------------------------
do $$
begin
  begin
    create extension if not exists pg_cron;
  exception when others then
    raise notice 'pg_cron could not be created here (%). Enable it from the '
                 'Supabase dashboard, then schedule accrue_running_infusions() '
                 'hourly by hand.', sqlerrm;
  end;

  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.schedule(
      'fluid-infusion-accrual',
      '0 * * * *',
      $job$ select public.accrue_running_infusions(); $job$
    );
    raise notice 'Scheduled fluid-infusion-accrual hourly.';
  else
    raise notice 'pg_cron absent: accrue_running_infusions() is installed but NOT scheduled.';
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Backfill: existing fluid and blood orders, recognised by name, route and
--    unit. Anything unrecognised stays a medication.
-- ---------------------------------------------------------------------------
with classified as (
  select id,
         schedule ->> 'kind' as kind,
         case
           when medication_name ~* '(whole blood|packed (red )?cells|prbc|fresh frozen|\mffp\M|platelet|cryo)'
             then 'bloodComponent'
           when medication_name ~* 'albumin' then 'albumin'
           when medication_name ~* '(gelatin|gelofusin|haemaccel|hydroxyethyl|\mhes\M|voluven|dextran)'
             then 'colloidSynthetic'
           when medication_name ~* '(3 ?%|hypertonic|8\.4|bicarbonate)' then 'crystalloidHypertonic'
           when medication_name ~* '(0\.45|0\.18|half[- ]normal)' then 'crystalloidHypotonic'
           when medication_name ~* '(ringer|hartmann|plasma-?lyte|saline|nacl|0\.9 ?%)'
             then 'crystalloidIsotonic'
           when medication_name ~* '(dextrose|glucose|\md5w?\M|\md10w?\M)' then 'dextrose'
         end as fluid_class
    from public.medication_orders
   where coalesce(therapy_category, 'medication') = 'medication'
     and route ilike 'iv%'
)
update public.medication_orders o
   set therapy_category = case when c.fluid_class = 'bloodComponent' then 'bloodProduct' else 'ivFluid' end,
       fluid_profile = jsonb_build_object(
         'purpose', case
                      when c.fluid_class = 'bloodComponent' then 'transfusion'
                      when c.fluid_class in ('albumin', 'colloidSynthetic') then 'volumeExpansion'
                      when c.kind = 'continuous' then 'maintenance'
                      else 'bolus'
                    end,
         'fluidClass', c.fluid_class)
  from classified c
 where o.id = c.id
   and c.fluid_class is not null
   and (c.fluid_class = 'bloodComponent' or lower(trim(o.unit)) = 'ml');

do $$
begin
  if to_regprocedure('public.accrue_running_infusions(timestamptz)') is null
     or to_regprocedure('public.post_discrete_administration(public.medication_administration)') is null then
    raise exception 'fluid balance posting functions are missing after migration';
  end if;
end $$;
