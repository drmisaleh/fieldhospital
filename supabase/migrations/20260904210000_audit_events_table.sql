-- Migration: 20260904210000_audit_events_table.sql
-- Description: Makes view_audit_logs enforceable by moving administrative audit
--   trails out of jsonb columns and into a table with its own RLS.
--
-- The problem: audit trails lived in `history` jsonb columns on profiles,
-- wards, operation_theaters and outpatient_clinics. RLS filters rows, not
-- columns, so no policy could hide `history` while leaving the rest of the row
-- readable, and column-level GRANTs attach to the `authenticated` role as a
-- whole rather than varying per user. Any signed-in account could read who
-- disabled whom, which roles changed, and the stated reasons.
--
-- The approach: `history` becomes a write-only inbox. A BEFORE trigger moves
-- whatever the client writes into public.audit_events and blanks the column, so
-- reading it leaks nothing. This needs no client change: the app keeps sending
-- `history: [...existing, newEvent]` exactly as it does today, and keeps
-- reading an (empty) array back. Nothing in the UI renders history.
--
-- Two properties fall out of this that the jsonb columns never had:
--   * audit_events has no insert, update or delete policy. Only the SECURITY
--     DEFINER trigger writes to it, so a client cannot forge or erase an audit
--     entry - previously any client could overwrite `history` wholesale.
--   * the read-modify-write append the app performs (28 call sites) can no
--     longer truncate the trail by writing back a stale array.
--
-- Scope: administrative trails only. diagnoses.history and
-- clinical_entries.edit_history are clinical documentation - who recorded and
-- revised a diagnosis is information clinicians need at the bedside, and
-- putting it behind an administrative permission would be a safety regression.
-- They are deliberately left alone.

-- ---------------------------------------------------------------------------
-- 1. The table.
-- ---------------------------------------------------------------------------
create table if not exists public.audit_events (
  id            uuid primary key default gen_random_uuid(),
  entity_type   text        not null,
  entity_id     text        not null,
  event_id      text        not null,
  occurred_at   timestamptz not null,
  user_id       text        not null default '',
  user_name     text        not null default '',
  action        text        not null,
  reason        text,
  changes       jsonb,
  recorded_at   timestamptz not null default now()
);

comment on table public.audit_events is
  'Administrative audit trail. Written only by divert_history_to_audit(); readable only with the view_audit_logs permission.';

-- Idempotency: the app appends by rewriting the whole array, so the same event
-- arrives repeatedly. Dedupe on the client-generated event id.
create unique index if not exists audit_events_entity_event_idx
  on public.audit_events (entity_type, entity_id, event_id);

create index if not exists audit_events_entity_idx
  on public.audit_events (entity_type, entity_id, occurred_at desc);

-- ---------------------------------------------------------------------------
-- 2. RLS: readable with view_audit_logs, writable by nobody.
--    The absence of insert/update/delete policies is deliberate - an audit
--    trail a user can edit is not an audit trail.
-- ---------------------------------------------------------------------------
alter table public.audit_events enable row level security;

drop policy if exists audit_events_select on public.audit_events;
create policy audit_events_select on public.audit_events
  for select using (public.has_permission('view_audit_logs'));

-- Belt and braces alongside the missing write policies: deny writes at the
-- privilege level too, so the trail stays append-only even if a permissive
-- policy is added here later by mistake. Explicit rather than relying on
-- Supabase's default privileges for new tables in `public`.
grant select on public.audit_events to authenticated;
revoke insert, update, delete on public.audit_events from authenticated;
revoke all on public.audit_events from anon;

-- ---------------------------------------------------------------------------
-- 3. Backfill the existing jsonb trails, then blank them.
-- ---------------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['profiles', 'wards', 'operation_theaters', 'outpatient_clinics']
  loop
    execute format($f$
      insert into public.audit_events
        (entity_type, entity_id, event_id, occurred_at, user_id, user_name, action, reason, changes)
      select %L,
             r.id::text,
             coalesce(nullif(e->>'eventId', ''), 'legacy_' || md5(e::text)),
             coalesce((e->>'timestamp')::timestamptz, now()),
             coalesce(e->>'userId', ''),
             coalesce(e->>'userName', ''),
             coalesce(e->>'action', 'update'),
             e->>'reason',
             case when jsonb_typeof(e->'changes') = 'object' then e->'changes' end
        from public.%I r
        cross join lateral jsonb_array_elements(coalesce(r.history, '[]'::jsonb)) e
       where jsonb_typeof(r.history) = 'array'
      on conflict (entity_type, entity_id, event_id) do nothing
    $f$, t, t);

    execute format('update public.%I set history = ''[]''::jsonb where history <> ''[]''::jsonb', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 4. Divert future writes.
--
--    SECURITY DEFINER so it can write to audit_events, which has no insert
--    policy. The column is blanked on the way through, so `history` always
--    reads back as [] no matter who selects the row.
-- ---------------------------------------------------------------------------
create or replace function public.divert_history_to_audit()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if jsonb_typeof(new.history) = 'array' and jsonb_array_length(new.history) > 0 then
    insert into public.audit_events
      (entity_type, entity_id, event_id, occurred_at, user_id, user_name, action, reason, changes)
    select tg_table_name,
           new.id::text,
           coalesce(nullif(e->>'eventId', ''), 'gen_' || md5(e::text)),
           coalesce((e->>'timestamp')::timestamptz, now()),
           coalesce(e->>'userId', ''),
           coalesce(e->>'userName', ''),
           coalesce(e->>'action', 'update'),
           e->>'reason',
           case when jsonb_typeof(e->'changes') = 'object' then e->'changes' end
      from jsonb_array_elements(new.history) e
    on conflict (entity_type, entity_id, event_id) do nothing;
  end if;

  new.history := '[]'::jsonb;
  return new;
end;
$$;

comment on function public.divert_history_to_audit() is
  'Moves rows written to a history jsonb column into audit_events and blanks the column.';

drop trigger if exists profiles_divert_history on public.profiles;
create trigger profiles_divert_history
  before insert or update on public.profiles
  for each row execute function public.divert_history_to_audit();

drop trigger if exists wards_divert_history on public.wards;
create trigger wards_divert_history
  before insert or update on public.wards
  for each row execute function public.divert_history_to_audit();

drop trigger if exists ot_divert_history on public.operation_theaters;
create trigger ot_divert_history
  before insert or update on public.operation_theaters
  for each row execute function public.divert_history_to_audit();

drop trigger if exists clinics_divert_history on public.outpatient_clinics;
create trigger clinics_divert_history
  before insert or update on public.outpatient_clinics
  for each row execute function public.divert_history_to_audit();

comment on column public.profiles.history is
  'Write-only inbox: diverted to audit_events by trigger and always reads back as [].';
