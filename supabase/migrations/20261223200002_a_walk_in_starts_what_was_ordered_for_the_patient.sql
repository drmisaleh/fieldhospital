-- A walk-in starts what was ordered for the patient's next visit.
--
-- 20261223200001 moves the orders held for a patient's booked or missed
-- visit at a clinic to the visit they arrive on, and starts them. It runs
-- when a visit is checked in through set_opd_visit_state - but a walk-in
-- is not checked in: the desk creates it already arrived (waiting), so the
-- move never ran for one, and a patient who came back as a walk-in still
-- had their tests waiting on the booking.
--
-- An outpatient visit inserted as already arrived now runs it too. A
-- booking inserted for later does not: it starts its orders when it is
-- checked in. Inserts with no signed-in user (seeds, maintenance) are left
-- alone, as release_orders_on_arrival asks for one.

create or replace function public.release_orders_on_walk_in()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null or new.type <> 'opd' then
    return null;
  end if;
  if public.opd_visit_state(new) in ('waiting', 'ready', 'inConsultation') then
    perform public.release_orders_on_arrival(new.id);
  end if;
  return null;
end;
$$;

revoke execute on function public.release_orders_on_walk_in() from public, anon;

drop trigger if exists encounters_release_orders_on_walk_in on public.encounters;
create trigger encounters_release_orders_on_walk_in
  after insert on public.encounters
  for each row execute function public.release_orders_on_walk_in();
