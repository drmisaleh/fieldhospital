-- A patient moves between ER rooms, and the move is kept.
--
-- An ER visit's room was set once, at the desk, and nothing changed it
-- after: a patient re-triaged Red stayed listed in the Green room. Rooms
-- also had a capacity that nothing checked.
--
-- move_er_room moves an open ER visit to another room (or to none),
-- for whoever edits encounters. The room must be active and offered to the
-- visit's service line (the line's own rooms, or general ones). A full
-- room is refused (hint room_full) unless the move says it knows
-- (p_allow_full), so the desk is warned and decides. Every move is kept in
-- er_room_moves, with who and why.
--
-- The room is not changed by editing the encounter row any more: a
-- signed-in user changing er_room_id directly is refused.

create table if not exists public.er_room_moves (
  id uuid primary key default gen_random_uuid(),
  encounter_id uuid not null references public.encounters(id) on delete restrict,
  from_room_id uuid references public.er_rooms(id) on delete restrict,
  to_room_id uuid references public.er_rooms(id) on delete restrict,
  reason text,
  moved_at timestamptz not null default now(),
  moved_by uuid,
  moved_by_name text not null default 'Staff'
);

create index if not exists er_room_moves_encounter_idx on public.er_room_moves (encounter_id, moved_at);

alter table public.er_room_moves enable row level security;

drop policy if exists er_room_moves_select on public.er_room_moves;
create policy er_room_moves_select on public.er_room_moves
  for select using (public.is_active_user());

revoke all on public.er_room_moves from anon;
revoke insert, update, delete on public.er_room_moves from authenticated;
grant select on public.er_room_moves to authenticated;

-- Open ER visits in a room now.
create or replace function public.er_room_occupancy(p_room_id uuid, p_except uuid default null)
returns int
language sql
stable
security definer
set search_path = public
as $$
  select count(*)::int
    from public.encounters e
   where e.er_room_id = p_room_id
     and e.type = 'er'
     and e.discharge_date_time is null
     and e.cancelled_at is null
     and coalesce(e.is_no_show, false) = false
     and e.id is distinct from p_except;
$$;

revoke all on function public.er_room_occupancy(uuid, uuid) from public, anon;
grant execute on function public.er_room_occupancy(uuid, uuid) to authenticated;

create or replace function public.move_er_room(
  p_encounter_id uuid,
  p_room_id uuid,
  p_reason text default null,
  p_allow_full boolean default false
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_enc public.encounters%rowtype;
  v_room public.er_rooms%rowtype;
  v_name text;
begin
  if auth.uid() is null then
    raise exception 'Sign in to move a patient.' using errcode = '42501';
  end if;
  if not public.has_permission('edit_encounter') then
    raise exception 'Moving a patient between rooms requires the edit_encounter permission.'
      using errcode = '42501';
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Encounter % not found', p_encounter_id;
  end if;
  if v_enc.type <> 'er' then
    raise exception 'Only an ER visit is in an ER room.' using hint = 'not_er';
  end if;
  if v_enc.discharge_date_time is not null or v_enc.cancelled_at is not null then
    raise exception 'This visit is closed and is kept as it closed.'
      using hint = 'encounter_closed';
  end if;
  if v_enc.er_room_id is not distinct from p_room_id then
    return;
  end if;

  if p_room_id is not null then
    select * into v_room from public.er_rooms where id = p_room_id;
    if not found or not v_room.is_active then
      raise exception 'That room is not in use.';
    end if;
    if v_room.service_line_id is not null
       and v_room.service_line_id is distinct from v_enc.service_line_id then
      raise exception '% is kept for another service line.', v_room.name;
    end if;
    if v_room.capacity > 0
       and public.er_room_occupancy(p_room_id, p_encounter_id) >= v_room.capacity
       and not coalesce(p_allow_full, false) then
      raise exception '% is full.', v_room.name
        using hint = 'room_full',
              detail = format('%s of %s places taken', public.er_room_occupancy(p_room_id, p_encounter_id), v_room.capacity);
    end if;
  end if;

  update public.encounters set er_room_id = p_room_id where id = p_encounter_id;

  select coalesce(p.name, 'Staff') into v_name from public.profiles p where p.id = auth.uid();
  insert into public.er_room_moves (encounter_id, from_room_id, to_room_id, reason, moved_by, moved_by_name)
  values (p_encounter_id, v_enc.er_room_id, p_room_id, nullif(trim(coalesce(p_reason, '')), ''),
          auth.uid(), coalesce(v_name, 'Staff'));
end;
$$;

revoke all on function public.move_er_room(uuid, uuid, text, boolean) from public, anon;
grant execute on function public.move_er_room(uuid, uuid, text, boolean) to authenticated;

-- The room changes only through move_er_room.
create or replace function public.guard_er_room_move()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is not null
     and current_user in ('authenticated', 'anon')
     and new.er_room_id is distinct from old.er_room_id then
    raise exception 'A patient is moved between rooms with Move room, which keeps the move.'
      using hint = 'use_move_er_room';
  end if;
  return new;
end;
$$;

drop trigger if exists encounters_guard_er_room on public.encounters;
create trigger encounters_guard_er_room
  before update of er_room_id on public.encounters
  for each row execute function public.guard_er_room_move();
