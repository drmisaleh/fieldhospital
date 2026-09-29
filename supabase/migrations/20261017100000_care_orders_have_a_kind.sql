-- Migration: 20261017100000_care_orders_have_a_kind.sql
-- Description: Code status, isolation, precautions, restraint, diet,
--              activity, weight-bearing, oxygen and devices in place are
--              nursing instructions with a kind; one of each is in force.
--
-- Code status and isolation were recorded nowhere, and the rest only as free
-- text nothing could tell apart - "NPO" beside "turn two-hourly". The app now
-- writes each as a nursing instruction whose details say its kind
-- (details.kind), what it says (details.spec) and what it is in force for
-- (details.careScope: the limb, the precaution, the device). It keeps the
-- standing lifecycle: acknowledged, in force until discontinued, with its
-- history. This makes two things true of them here:
--
--   - Some kinds are decisions nursing carries out but does not make: code
--     status, restraint, diet, activity, weight-bearing and oxygen are
--     ordered by whoever may place orders, or taken from them as a verbal
--     order (enter_verbal_order), and nobody else. Nursing may start
--     isolation, precautions and a device in place.
--   - One of each kind and scope is in force. An order that comes into force
--     - written, or released from a hold - discontinues the open one it
--     replaces, with "Replaced by: ..." as the reason on its history, the
--     way discontinue_order would; details.replacedById names the new one.
--     A held order replaces nothing until it is released, so a post-op diet
--     waiting for the patient's return leaves the pre-op nil by mouth in
--     force until then.
--
-- A nurse's new isolation order has to close the old one, which
-- guard_standing_order keeps for whoever may place orders; the replacement
-- says so through app.care_order_supersede, set only here.

-- ---------------------------------------------------------------------------
-- 1. Who may order which kind
-- ---------------------------------------------------------------------------
create or replace function public.guard_care_order_kind()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- Migrations and the service role.
  if auth.uid() is null then
    return new;
  end if;
  if new.category::text <> 'nursingInstruction'
     or coalesce(new.details ->> 'kind', '') not in (
       'codeStatus', 'restraint', 'diet', 'activity', 'weightBearing', 'oxygen'
     ) then
    return new;
  end if;
  -- Carrying it out - acknowledging, recording a round - is not ordering it.
  if tg_op = 'UPDATE'
     and new.category is not distinct from old.category
     and new.details -> 'kind' is not distinct from old.details -> 'kind'
     and new.details -> 'spec' is not distinct from old.details -> 'spec' then
    return new;
  end if;
  if public.has_permission('create_clinical_plan') then
    return new;
  end if;
  -- A verbal or telephone order, entered in the name of the doctor who gave
  -- it and cosigned by them.
  if coalesce(current_setting('app.verbal_order', true), '') = 'on' then
    return new;
  end if;
  raise exception 'A % order is placed by whoever may place orders, or taken from them as a verbal order.',
    case new.details ->> 'kind'
      when 'codeStatus' then 'code status'
      when 'weightBearing' then 'weight-bearing'
      else new.details ->> 'kind'
    end
    using errcode = '42501';
end;
$$;

comment on function public.guard_care_order_kind() is
  'Refuses a code status, restraint, diet, activity, weight-bearing or oxygen '
  'order from anyone who may not place orders, unless entered as a verbal order.';

drop trigger if exists actions_guard_care_order_kind on public.actions;
create trigger actions_guard_care_order_kind
  before insert or update of details, category on public.actions
  for each row execute function public.guard_care_order_kind();

revoke execute on function public.guard_care_order_kind() from public, anon;

-- ---------------------------------------------------------------------------
-- 2. One of each in force
-- ---------------------------------------------------------------------------
create or replace function public.supersede_care_order()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_kind   text := new.details ->> 'kind';
  v_scope  text := coalesce(new.details ->> 'careScope', '');
  v_reason text;
  v_name   text;
begin
  if new.category::text <> 'nursingInstruction' or coalesce(v_kind, '') = '' then
    return null;
  end if;
  -- Coming into force: open and not held.
  if lower(new.status) in (
       'completed', 'reviewed', 'discontinued', 'executed', 'seen',
       'performed', 'reported', 'cancelled', 'held'
     ) then
    return null;
  end if;
  -- Written, or released from its hold. Any other step - acknowledged, say -
  -- leaves the others as they are.
  if tg_op = 'UPDATE' and lower(old.status) <> 'held' then
    return null;
  end if;

  v_reason := 'Replaced by: ' || coalesce(nullif(btrim(new.title), ''), v_kind);
  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.status_reason', v_reason, true);
  perform set_config('app.care_order_supersede', 'on', true);
  update public.actions
     set status  = 'discontinued',
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'discontinueReason', v_reason,
           'discontinuedAt', date_trunc('milliseconds', now()),
           'discontinuedBy', coalesce(v_name, 'Staff'),
           'discontinuedById', auth.uid(),
           'replacedById', new.id
         )
   where encounter_id = new.encounter_id
     and id <> new.id
     and category = 'nursingInstruction'
     and details ->> 'kind' = v_kind
     and coalesce(details ->> 'careScope', '') = v_scope
     and lower(status) not in (
       'completed', 'reviewed', 'discontinued', 'executed', 'seen',
       'performed', 'reported', 'cancelled', 'held'
     );
  perform set_config('app.care_order_supersede', '', true);
  perform set_config('app.status_reason', '', true);
  return null;
end;
$$;

comment on function public.supersede_care_order() is
  'When a care order comes into force - written, or released from a hold - '
  'discontinues the open order of the same kind and scope it replaces.';

drop trigger if exists actions_supersede_care_order on public.actions;
create trigger actions_supersede_care_order
  after insert or update of status on public.actions
  for each row execute function public.supersede_care_order();

revoke execute on function public.supersede_care_order() from public, anon;

create index if not exists actions_care_order_kind_idx
  on public.actions (encounter_id, (details ->> 'kind'))
  where category = 'nursingInstruction';

-- ---------------------------------------------------------------------------
-- 3. A replacement may close the order it replaces
-- ---------------------------------------------------------------------------
-- As in 20261008100000, with the one allowance above.
create or replace function public.guard_standing_order()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- Migrations and the service role.
  if auth.uid() is null then
    return new;
  end if;
  -- Changing its category is not a way out of this.
  if old.category::text not in ('nursingInstruction', 'monitoring')
     and new.category::text not in ('nursingInstruction', 'monitoring') then
    return new;
  end if;
  if lower(new.status) = lower(old.status) then
    return new;
  end if;
  -- The statuses ClinicalAction.isCompleted counts as done, and cancelled.
  if lower(new.status) not in (
    'completed', 'reviewed', 'discontinued', 'executed', 'seen',
    'performed', 'reported', 'cancelled'
  ) then
    return new;
  end if;
  if public.has_permission('create_clinical_plan') then
    return new;
  end if;
  -- A care order closed by the one that replaces it (supersede_care_order).
  if coalesce(current_setting('app.care_order_supersede', true), '') = 'on' then
    return new;
  end if;
  raise exception 'A standing order stays in force until whoever may place orders discontinues it.'
    using errcode = '42501';
end;
$$;

notify pgrst, 'reload schema';
