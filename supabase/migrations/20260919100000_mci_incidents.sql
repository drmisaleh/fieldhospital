-- Phase 2: MCI Incident Entity & Permissions
-- Establishes mci_incidents table, one-live-incident invariant, encounter tag tracking,
-- and definer RPCs for declaration and stand-down.
-- References: docs/mci-mode-design.md §Phase 2

do $$ begin
  create type public.mci_incident_type as enum (
    'trauma',
    'conflict',
    'explosion',
    'rta',
    'outbreak',
    'natural_disaster',
    'other'
  );
exception
  when duplicate_object then null;
end $$;

create table if not exists public.mci_incidents (
  id               uuid primary key default gen_random_uuid(),
  name             text not null,
  incident_type    public.mci_incident_type not null default 'other',
  notes            text,
  tag_prefix       text not null,
  casualty_seq     int  not null default 0,
  declared_at      timestamptz not null default now(),
  declared_by_id   uuid references auth.users (id),
  declared_by      text not null,
  stood_down_at    timestamptz,
  stood_down_by_id uuid references auth.users (id)
);

-- Enable RLS
alter table public.mci_incidents enable row level security;

-- Everyone on shift can view incidents so banners & boards reach all staff
create policy "mci_incidents_select" on public.mci_incidents
  for select using (public.is_active_user());

-- Enforce exactly one live incident at a time
create unique index if not exists mci_incidents_one_live
  on public.mci_incidents ((stood_down_at is null))
  where stood_down_at is null;

-- Add incident FK and casualty tag to encounters
alter table public.encounters
  add column if not exists mci_incident_id uuid references public.mci_incidents (id),
  add column if not exists casualty_tag text;

create index if not exists encounters_mci_incident_idx
  on public.encounters (mci_incident_id, "timestamp" desc)
  where mci_incident_id is not null;

-- One tag per incident, case- and whitespace-insensitively
create unique index if not exists encounters_mci_tag_uniq
  on public.encounters (mci_incident_id, upper(trim(casualty_tag)))
  where mci_incident_id is not null and casualty_tag is not null;

-- RPC: Declare MCI incident
create or replace function public.declare_mci_incident(
  p_name text,
  p_incident_type text default 'other',
  p_notes text default null
) returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_incident_id uuid;
  v_user_id     uuid;
  v_user_name   text;
  v_prefix      text;
begin
  if not public.has_permission('declare_mci') then
    raise exception 'Permission denied: declare_mci required' using errcode = '42501';
  end if;

  if exists (select 1 from public.mci_incidents where stood_down_at is null) then
    raise exception 'A live MCI incident is already active';
  end if;

  v_user_id := auth.uid();
  select coalesce(raw_user_meta_data->>'full_name', email, 'Unknown')
    into v_user_name
    from auth.users
   where id = v_user_id;

  v_prefix := upper('MCI-' || to_char(now(), 'DDMON') || '-');

  insert into public.mci_incidents (
    name,
    incident_type,
    notes,
    tag_prefix,
    casualty_seq,
    declared_at,
    declared_by_id,
    declared_by
  ) values (
    trim(p_name),
    p_incident_type::public.mci_incident_type,
    nullif(trim(p_notes), ''),
    v_prefix,
    0,
    now(),
    v_user_id,
    coalesce(v_user_name, 'Staff')
  ) returning id into v_incident_id;

  return v_incident_id;
end $$;

grant execute on function public.declare_mci_incident(text, text, text) to authenticated;

-- RPC: Stand down MCI incident
create or replace function public.stand_down_mci_incident(p_incident_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.has_permission('declare_mci') then
    raise exception 'Permission denied: declare_mci required' using errcode = '42501';
  end if;

  update public.mci_incidents
     set stood_down_at = now(),
         stood_down_by_id = auth.uid()
   where id = p_incident_id
     and stood_down_at is null;
end $$;

grant execute on function public.stand_down_mci_incident(uuid) to authenticated;

-- Enable Supabase Realtime for mci_incidents
alter table public.mci_incidents replica identity full;

do $$ begin
  alter publication supabase_realtime add table public.mci_incidents;
exception
  when duplicate_object then null;
end $$;
