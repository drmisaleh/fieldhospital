-- A visit's medicines go with the patient when the visit ends.
--
-- Discharge closed the encounter and left its medication orders active
-- (the 2026-10-09 review). Admitted from the ER, the patient's ceftriaxone
-- stayed on the closed ER visit: the ward's MAR, which reads the admission,
-- never showed it and its doses were missed, while the dose sweep kept
-- raising "due" against the closed chart and pharmacy kept supplying it.
-- Discharged home, the orders stayed active for ever.
--
-- When a visit is discharged - by execute_encounter_discharge or any other
-- path that sets discharge_date_time - each active or held administered
-- order on it is:
--   - carried onto the admission, when the visit ends in an immediate
--     admission: the order, and the doses still to come, move to the
--     admission's chart, under its list of orders outside a plan
--     (encounter_order_list). The admitting team stops what it does not
--     want. (The user's choice, 2026-10-09.)
--   - stopped otherwise - home, against advice, transferred out, died, a
--     clinic visit or an admission booked for later - with the reason, as
--     set_medication_order_status stops one: its doses to come cancelled,
--     pharmacy told by the stop trigger.
-- Each is logged on the order (medication_order_actions, changes.byDischarge),
-- and a reverted discharge (revert_encounter_discharge, or any path that
-- clears discharge_date_time) puts back every order still as the discharge
-- left it: moved back to this visit and its plan, or resumed as it was.
--
-- Take-home prescriptions (order_kind 'supply') and an internal transfer,
-- which keeps the same encounter, are untouched.
--
-- DATABASE IMPACT
--   encounters           new AFTER UPDATE OF discharge_date_time trigger
--   medication_orders    encounter_id/plan_id or status changed by it, logged
--   medication_occurrences  moved with their order, or cancelled and marked
--   data migration       none (no active order sits on a closed visit today)
--   RLS / indexes        none

create or replace function public.encounters_reconcile_medicines()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_now     timestamptz := now();
  v_uid     uuid := auth.uid();
  v_name    text;
  v_follow  public.encounters;
  v_admit   boolean := false;
  v_list    uuid;
  v_reason  text;
  v_order   public.medication_orders;
  v_act     public.medication_order_actions;
begin
  select name into v_name from public.profiles where id = v_uid;

  -- The visit ends.
  if old.discharge_date_time is null and new.discharge_date_time is not null then
    if new.follow_up_encounter_id is not null then
      select * into v_follow from public.encounters where id = new.follow_up_encounter_id;
      v_admit := found
        and new.disposition = 'inpatientAdmission'
        and v_follow.type = 'admission'
        and not coalesce(v_follow.is_admission_scheduled, false);
    end if;
    v_reason := case new.disposition
      when 'deceased'        then 'Patient died'
      when 'referToHospital' then 'Patient transferred out'
      else 'Patient discharged'
    end;
    if v_admit then
      v_list := public.encounter_order_list(v_follow.id);
    end if;

    perform set_config('app.medication_status', 'on', true);
    for v_order in
      select * from public.medication_orders
       where encounter_id = new.id
         and coalesce(order_kind, 'administered') = 'administered'
         and status in ('active', 'onHold')
       for update
    loop
      if v_admit then
        update public.medication_orders
           set encounter_id = v_follow.id,
               plan_id      = v_list,
               updated_at   = v_now
         where id = v_order.id;
        update public.medication_occurrences
           set encounter_id = v_follow.id
         where medication_order_id = v_order.id
           and status in ('scheduled', 'due');
        insert into public.medication_order_actions
          (medication_order_id, medication_name, action_type, performed_at,
           performed_by_id, reason, plan_id, changes)
        -- Logged against the plan it came from: the admission's list is
        -- removed with the admission if the discharge is reverted.
        values (v_order.id, v_order.medication_name, 'adjust', v_now, v_uid::text,
                'Continued on admission', v_order.plan_id,
                jsonb_build_object(
                  'byDischarge', new.id,
                  'encounterId', jsonb_build_object('from', new.id, 'to', v_follow.id),
                  'planId', v_order.plan_id));
      else
        update public.medication_orders
           set status             = 'discontinued',
               stop_at            = v_now,
               discontinued_at    = v_now,
               discontinued_by    = coalesce(v_name, 'Discharge'),
               discontinued_by_id = v_uid::text,
               discontinue_reason = v_reason,
               updated_at         = v_now
         where id = v_order.id;
        update public.medication_occurrences
           set status   = 'cancelled',
               metadata = coalesce(metadata, '{}'::jsonb)
                          || jsonb_build_object('cancelledByDischarge', new.id)
         where medication_order_id = v_order.id
           and status in ('scheduled', 'due');
        insert into public.medication_order_actions
          (medication_order_id, medication_name, action_type, performed_at,
           performed_by_id, reason, plan_id, changes)
        values (v_order.id, v_order.medication_name, 'stop', v_now, v_uid::text,
                v_reason, v_order.plan_id,
                jsonb_build_object(
                  'byDischarge', new.id,
                  'fromStatus', v_order.status,
                  'stopAt', v_order.stop_at));
      end if;
    end loop;
    perform set_config('app.medication_status', '', true);

  -- The discharge is reverted: what it did to each order, still as it left
  -- it, is undone.
  elsif old.discharge_date_time is not null and new.discharge_date_time is null then
    perform set_config('app.medication_status', 'on', true);
    -- Every entry a discharge of this visit logged, newest first; each acts
    -- only on an order still in the state it left, so an earlier
    -- discharge's entry, already undone, matches nothing.
    for v_act in
      select a.*
        from public.medication_order_actions a
       where a.changes ->> 'byDischarge' = new.id::text
       order by a.performed_at desc, a.action_type desc
    loop
      select * into v_order from public.medication_orders
       where id = v_act.medication_order_id
         for update;
      continue when not found;

      if v_act.action_type = 'adjust'
         and v_order.encounter_id::text = v_act.changes -> 'encounterId' ->> 'to'
         and v_order.status in ('active', 'onHold') then
        update public.medication_orders
           set encounter_id = new.id,
               plan_id      = coalesce((v_act.changes ->> 'planId')::uuid, plan_id),
               updated_at   = v_now
         where id = v_order.id;
        update public.medication_occurrences
           set encounter_id = new.id
         where medication_order_id = v_order.id
           and encounter_id = v_order.encounter_id
           and status in ('scheduled', 'due');
        insert into public.medication_order_actions
          (medication_order_id, medication_name, action_type, performed_at,
           performed_by_id, reason, plan_id, changes)
        values (v_order.id, v_order.medication_name, 'adjust', v_now, v_uid::text,
                'Discharge reverted: back on this visit',
                coalesce((v_act.changes ->> 'planId')::uuid, v_order.plan_id),
                jsonb_build_object(
                  'encounterId', jsonb_build_object('from', v_order.encounter_id, 'to', new.id)));
        -- The admission's list of orders, made for these and now empty, goes
        -- with the admission the revert removes.
        delete from public.plans p
         where p.id = v_order.plan_id
           and p.kind = 'orders'
           and not exists (select 1 from public.medication_orders m where m.plan_id = p.id)
           and not exists (select 1 from public.actions x where x.plan_id = p.id);

      elsif v_act.action_type = 'stop'
            and v_order.status = 'discontinued'
            and v_order.discontinued_at = v_act.performed_at then
        update public.medication_orders
           set status             = (v_act.changes ->> 'fromStatus')::public.medication_order_status,
               stop_at            = (v_act.changes ->> 'stopAt')::timestamptz,
               discontinued_at    = null,
               discontinued_by    = null,
               discontinued_by_id = null,
               discontinue_reason = null,
               updated_at         = v_now
         where id = v_order.id;
        update public.medication_occurrences
           set status   = 'scheduled',
               metadata = metadata - 'cancelledByDischarge'
         where medication_order_id = v_order.id
           and status = 'cancelled'
           and metadata ->> 'cancelledByDischarge' = new.id::text;
        insert into public.medication_order_actions
          (medication_order_id, medication_name, action_type, performed_at,
           performed_by_id, reason, plan_id)
        values (v_order.id, v_order.medication_name, 'resume', v_now, v_uid::text,
                'Discharge reverted', v_order.plan_id);
      end if;
    end loop;
    perform set_config('app.medication_status', '', true);
  end if;

  return null;
end;
$$;

drop trigger if exists encounters_reconcile_medicines on public.encounters;
create trigger encounters_reconcile_medicines
  after update of discharge_date_time on public.encounters
  for each row
  when (old.discharge_date_time is distinct from new.discharge_date_time
        and (old.discharge_date_time is null or new.discharge_date_time is null))
  execute function public.encounters_reconcile_medicines();

revoke execute on function public.encounters_reconcile_medicines() from public, anon, authenticated;
