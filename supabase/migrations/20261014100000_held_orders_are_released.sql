-- Migration: 20261014100000_held_orders_are_released.sql
-- Description: Orders written now to start later - post-op orders, released
--              when the patient arrives from theatre - are held until
--              someone releases them.
--
-- A post-operative plan written in theatre went live the moment it was
-- saved: neuro obs "overdue" while the patient was still on the table,
-- dressings "pending" on a patient not yet on the ward.
--
--   - An order is written held: status 'held', with the status it starts in
--     kept as details.releaseStatus and what it waits for as
--     details.holdUntil ("On arrival from theatre"). The plan form writes
--     them; nothing here changes how orders are inserted.
--   - release_orders starts them: each held order goes to its
--     releaseStatus, stamped with who released it and when
--     (details.releasedAt/By/ById). For whoever carries out nursing care or
--     places orders. Its event in action_events is a status change from
--     held.

create or replace function public.release_orders(p_action_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name  text;
  v_count integer;
begin
  if auth.uid() is null then
    raise exception 'Sign in to release an order.' using errcode = '42501';
  end if;
  if not (public.has_permission('nursing_care_plans')
          or public.has_permission('create_clinical_plan')) then
    raise exception 'Releasing held orders is for the ward or whoever may place orders.'
      using errcode = '42501';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  update public.actions
     set status  = coalesce(nullif(btrim(details ->> 'releaseStatus'), ''), 'requested'),
         details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'releasedAt', date_trunc('milliseconds', now()),
           'releasedBy', coalesce(v_name, 'Staff'),
           'releasedById', auth.uid()
         )
   where id = any (p_action_ids)
     and lower(status) = 'held';
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

comment on function public.release_orders(uuid[]) is
  'Starts held orders: each goes to its releaseStatus, stamped with who '
  'released it. Returns how many were released.';

revoke execute on function public.release_orders(uuid[]) from public, anon;
grant execute on function public.release_orders(uuid[]) to authenticated, service_role;
