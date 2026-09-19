-- Migration: 20260919400000_triage_events.sql
-- Description: Triage History & Retriage Tracking audit trail
-- References: docs/mci-mode-design.md §Phase 5

create table if not exists public.triage_events (
  id               uuid primary key default gen_random_uuid(),
  encounter_id     uuid not null references public.encounters (id) on delete cascade,
  patient_id       uuid not null references public.patients (id) on delete cascade,
  mci_incident_id  uuid references public.mci_incidents (id) on delete set null,
  level            public.er_triage_level not null,
  previous_level   public.er_triage_level,
  reason           text,
  recorded_at      timestamptz not null default now(),
  recorded_by_id   uuid references auth.users (id),
  recorded_by      text not null
);

create index if not exists triage_events_encounter_idx
  on public.triage_events (encounter_id, recorded_at desc);

create index if not exists triage_events_patient_idx
  on public.triage_events (patient_id, recorded_at desc);

-- Enable RLS
alter table public.triage_events enable row level security;

create policy "triage_events_select" on public.triage_events
  for select using (public.is_active_user());

-- Realtime publication
do $$
begin
  alter publication supabase_realtime add table public.triage_events;
exception
  when others then null;
end $$;

-- Trigger to automatically log every triage assignment or reassignment
create or replace function public.log_triage_event()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_user_name text;
  v_reason    text;
begin
  if new.triage_level is null then
    return new;
  end if;

  if tg_op = 'UPDATE' and new.triage_level is not distinct from old.triage_level then
    return new;
  end if;

  select coalesce(p.name, u.raw_user_meta_data->>'full_name', u.email, 'Staff')
    into v_user_name
    from auth.users u
    left join public.profiles p on p.id = u.id
   where u.id = auth.uid();

  v_user_name := coalesce(v_user_name, 'Staff');

  -- Read optional reason passed via session config
  v_reason := nullif(trim(current_setting('app.triage_reason', true)), '');

  insert into public.triage_events (
    encounter_id,
    patient_id,
    mci_incident_id,
    level,
    previous_level,
    reason,
    recorded_at,
    recorded_by_id,
    recorded_by
  ) values (
    new.id,
    new.patient_id,
    new.mci_incident_id,
    new.triage_level,
    case when tg_op = 'UPDATE' then old.triage_level else null end,
    v_reason,
    now(),
    auth.uid(),
    v_user_name
  );

  return new;
end;
$$;

drop trigger if exists trg_log_triage_event on public.encounters;
create trigger trg_log_triage_event
  after insert or update of triage_level on public.encounters
  for each row execute function public.log_triage_event();

-- RPC to re-triage an encounter with an explicit clinical justification reason
create or replace function public.retriage_encounter(
  p_encounter_id uuid,
  p_new_level    text,
  p_reason       text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_parsed_level public.er_triage_level;
begin
  if not public.has_permission('triage_patient') then
    raise exception 'Changing triage level requires triage_patient permission';
  end if;

  begin
    v_parsed_level := lower(trim(p_new_level))::public.er_triage_level;
  exception
    when others then
      raise exception 'Invalid triage level: %', p_new_level;
  end;

  -- Set session config for the trigger to capture in the triage_events log
  perform set_config('app.triage_reason', coalesce(p_reason, ''), true);

  update public.encounters
     set triage_level = v_parsed_level
   where id = p_encounter_id;

  if not found then
    raise exception 'Encounter % not found', p_encounter_id;
  end if;
end;
$$;

grant execute on function public.retriage_encounter(uuid, text, text) to authenticated;
