-- A ward's shift handover is kept.
--
-- The ward station's handover note was a text box on the screen: nothing
-- saved it, so it was gone when the nurse left the page, nobody else saw
-- it, and nobody could tell who had written what, or when.
--
-- ward_handovers keeps each note a ward's staff hand over, with who wrote
-- it and when; notes are added, never changed or removed - a correction is
-- the next note. add_ward_handover writes one, for whoever carries out the
-- ward's care (nursing_care_plans) or writes its plans
-- (create_clinical_plan), on an active ward.

create table if not exists public.ward_handovers (
  id uuid primary key default gen_random_uuid(),
  ward_id uuid not null references public.wards(id) on delete restrict,
  note text not null check (btrim(note) <> ''),
  written_at timestamptz not null default now(),
  written_by uuid,
  written_by_name text not null default 'Staff'
);

create index if not exists ward_handovers_ward_idx on public.ward_handovers (ward_id, written_at desc);

alter table public.ward_handovers enable row level security;

drop policy if exists ward_handovers_select on public.ward_handovers;
create policy ward_handovers_select on public.ward_handovers
  for select using (public.is_active_user());

revoke all on public.ward_handovers from anon;
revoke insert, update, delete on public.ward_handovers from authenticated;
grant select on public.ward_handovers to authenticated;

create or replace function public.add_ward_handover(p_ward_id uuid, p_note text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_name text;
begin
  if auth.uid() is null then
    raise exception 'Sign in to hand over.' using errcode = '42501';
  end if;
  if not (public.has_permission('nursing_care_plans') or public.has_permission('create_clinical_plan')) then
    raise exception 'Handing over a ward is for its nurses and clinicians.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.wards where id = p_ward_id and is_active) then
    raise exception 'That ward is not in use.';
  end if;
  if nullif(btrim(coalesce(p_note, '')), '') is null then
    raise exception 'Write the handover first.';
  end if;

  select coalesce(p.name, 'Staff') into v_name from public.profiles p where p.id = auth.uid();
  insert into public.ward_handovers (ward_id, note, written_by, written_by_name)
  values (p_ward_id, btrim(p_note), auth.uid(), coalesce(v_name, 'Staff'))
  returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public.add_ward_handover(uuid, text) from public, anon;
grant execute on function public.add_ward_handover(uuid, text) to authenticated;
