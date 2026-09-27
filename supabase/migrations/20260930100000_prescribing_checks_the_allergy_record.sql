-- =============================================================================
-- The database checks every order against the allergy record
-- =============================================================================
-- Phase 5 of the structured allergy record (docs/allergy-design.md). The app
-- checks as the drug is picked (phase 4); this is the check nothing can go
-- around. Every way an order is written ends in an insert into
-- medication_orders - a direct prescription, create_clinical_plan (the
-- clinical plan form, ER STAT, burns, OPD and MCI orders) and
-- modify_medication_order_atomic (every regimen change) - so one trigger
-- here covers all of them. Do not add a second check to those functions.
--
-- Before an order is inserted, or its drug changed, allergy_conflicts()
-- (20260929100000) is run for it. Conflicts the order's parent already
-- carried, at the same tier or worse, count as acknowledged: titrating an
-- order that was prescribed despite an allergy does not ask again, but an
-- allergy recorded since, or one grown more serious, does. What is left:
--
--   a hard stop needs allergy_override_reason of at least
--   allergy_override_min_reason() characters; a warning needs any reason;
--   information needs nothing.
--
-- Otherwise the insert is refused with SQLSTATE P0001, HINT
-- 'allergy_conflict' and, as DETAIL, the conflicts as JSON - which the app
-- turns back into its alert (AllergyConflictException.fromServer).
--
-- An order that goes through keeps what the server saw: allergy_conflicts
-- (the snapshot, info included), allergy_checked_at, and, when something was
-- overridden, allergy_override_reason and allergy_override_by_id. The
-- override is written to the order's trail as one allergyOverride action,
-- here rather than by the app, so it cannot be skipped or written twice.
-- A later edit that leaves the drug alone keeps them as they were.
--
-- Blood products are not checked: transfusion reactions have their own
-- record and interlock (20260916900000).
--
-- DATABASE IMPACT: four columns on medication_orders; two triggers on it,
-- each running allergy_conflicts() once per new order.

alter table public.medication_orders
  add column if not exists allergy_override_reason text,
  add column if not exists allergy_conflicts jsonb,
  add column if not exists allergy_checked_at timestamptz,
  add column if not exists allergy_override_by_id uuid;

comment on column public.medication_orders.allergy_override_reason is
  'Why the prescriber went ahead despite the allergy record. Required by the allergy gate when a conflict is not already acknowledged.';
comment on column public.medication_orders.allergy_conflicts is
  'What allergy_conflicts() returned when the order was written: the server''s snapshot, kept with the order.';

create or replace function public.medication_orders_allergy_gate()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_conflicts jsonb;
  v_parent    jsonb := '[]'::jsonb;
  v_unacked   jsonb;
  v_reason    text := nullif(trim(coalesce(new.allergy_override_reason, '')), '');
begin
  if coalesce(new.therapy_category, 'medication') = 'bloodProduct' then
    return new;
  end if;

  if tg_op = 'UPDATE'
     and new.patient_id is not distinct from old.patient_id
     and new.drug_product_id is not distinct from old.drug_product_id
     and new.medication_name is not distinct from old.medication_name
     and new.generic_name is not distinct from old.generic_name then
    -- Same drug: what was checked stays as it was.
    new.allergy_override_reason := old.allergy_override_reason;
    new.allergy_conflicts := old.allergy_conflicts;
    new.allergy_checked_at := old.allergy_checked_at;
    new.allergy_override_by_id := old.allergy_override_by_id;
    return new;
  end if;

  select coalesce(jsonb_agg(to_jsonb(c)), '[]'::jsonb) into v_conflicts
    from public.allergy_conflicts(new.patient_id, new.drug_product_id, new.medication_name, new.generic_name) c;

  if new.parent_order_id is not null then
    select coalesce(allergy_conflicts, '[]'::jsonb) into v_parent
      from public.medication_orders where id = new.parent_order_id;
    v_parent := coalesce(v_parent, '[]'::jsonb);
  end if;

  -- What the parent had not already been through, at this tier or worse.
  select coalesce(jsonb_agg(c), '[]'::jsonb) into v_unacked
    from jsonb_array_elements(v_conflicts) c
   where c->>'tier' <> 'info'
     and not exists (
       select 1 from jsonb_array_elements(v_parent) p
        where p->>'patient_allergy_id' = c->>'patient_allergy_id'
          and (case p->>'tier' when 'hardStop' then 2 when 'warning' then 1 else 0 end)
           >= (case c->>'tier' when 'hardStop' then 2 when 'warning' then 1 else 0 end));

  if (exists (select 1 from jsonb_array_elements(v_unacked) c where c->>'tier' = 'hardStop')
        and length(coalesce(v_reason, '')) < public.allergy_override_min_reason())
     or (jsonb_array_length(v_unacked) > 0 and v_reason is null) then
    raise exception '% runs into the patient''s allergy record.', new.medication_name
      using errcode = 'P0001',
            hint = 'allergy_conflict',
            detail = jsonb_build_object('medication_name', new.medication_name, 'conflicts', v_unacked)::text;
  end if;

  new.allergy_conflicts := v_conflicts;
  new.allergy_checked_at := now();
  if jsonb_array_length(v_unacked) > 0 then
    new.allergy_override_reason := v_reason;
    new.allergy_override_by_id := auth.uid();
  else
    -- Nothing to override: a reason here would read as one on the trail.
    new.allergy_override_reason := null;
    new.allergy_override_by_id := null;
  end if;
  return new;
end;
$$;

-- On every update, not only those naming the drug columns: an update that
-- names only allergy_override_reason or allergy_conflicts must still find
-- them put back.
drop trigger if exists medication_orders_allergy_gate on public.medication_orders;
create trigger medication_orders_allergy_gate
  before insert or update on public.medication_orders
  for each row execute function public.medication_orders_allergy_gate();

create or replace function public.medication_orders_log_allergy_override()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.allergy_override_reason is null then
    return null;
  end if;
  insert into public.medication_order_actions
    (medication_order_id, medication_name, action_type, performed_at, reason, changes, notes,
     performed_by_id, plan_id)
  values
    (new.id, new.medication_name, 'allergyOverride', now(), new.allergy_override_reason,
     jsonb_build_object('conflicts', new.allergy_conflicts),
     'Prescribed despite the allergy record: ' || coalesce((
       select string_agg((c->>'substance') || ' (' || (c->>'tier') || ')', ', ')
         from jsonb_array_elements(new.allergy_conflicts) c
        where c->>'tier' <> 'info'), 'see conflicts'),
     coalesce(new.allergy_override_by_id::text, auth.uid()::text),
     new.plan_id);
  return null;
end;
$$;

drop trigger if exists medication_orders_log_allergy_override on public.medication_orders;
create trigger medication_orders_log_allergy_override
  after insert on public.medication_orders
  for each row execute function public.medication_orders_log_allergy_override();

notify pgrst, 'reload schema';
