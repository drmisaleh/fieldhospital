-- Migration: 20260908150000_notifications.sql
-- Description: Staff notification inbox, plus the first event source
--   (laboratory and radiology order lifecycle).
--
-- Why the database generates these rather than the client:
--
--   * A notification has to exist whether or not its recipient's app is
--     running. Deriving alerts from the realtime streams the app already
--     subscribes to would mean a nurse who was logged out - or whose tablet
--     lost the network, which in a field hospital is the normal case - simply
--     never learns a result came back.
--   * Two devices signed in as the same user must agree on what is unread.
--     Client-derived alerts drift per device.
--   * "Was this seen, by whom, when" has to be a fact on a row, not widget
--     state, if it is ever going to be answerable.
--
-- One row per recipient, not one row per event ("fan-out on write"). The
-- alternative - a single row addressed to a role, expanded on read - was
-- rejected for two concrete reasons: supabase_flutter's .stream() accepts a
-- single .eq() filter and no OR, so a row addressed to either a user or their
-- role cannot be subscribed to without dropping to raw postgres_changes and
-- filtering by hand; and ten nurses cannot share one read_at, so it would need
-- a second receipts table immediately. Duplicating a text row per staff member
-- costs nothing at field-hospital staffing levels.
--
-- Scope: this migration is phase 1. It carries the inbox, its RLS, the fan-out
-- helper and the lab/radiology trigger. Critical vitals, dose-due sweeps
-- (which need pg_cron, being time-based rather than event-based) and
-- escalation are deliberately not here.

-- ---------------------------------------------------------------------------
-- 1. The inbox.
-- ---------------------------------------------------------------------------
create table if not exists public.notifications (
  id            uuid primary key default gen_random_uuid(),
  recipient_id  uuid        not null references public.profiles (id) on delete cascade,

  -- Free text rather than an enum, matching actions.status's reasoning: the
  -- vocabulary grows with every new event source, and a new source should be
  -- one migration, not two.
  category      text        not null,
  severity      text        not null default 'info'
                check (severity in ('info', 'warning', 'critical')),

  title         text        not null,
  body          text,

  -- Clinical context. Nullable because not every notification is about a
  -- patient (a roster change is not), and cascading is right for both: an
  -- alert about a deleted patient is noise.
  patient_id    uuid        references public.patients (id) on delete cascade,
  encounter_id  uuid        references public.encounters (id) on delete cascade,

  -- Provenance back to the row that caused this, so the UI can offer "open the
  -- thing itself" and so a misbehaving source can be traced from its output.
  source_table  text,
  source_id     uuid,

  -- go_router location the notification opens, e.g.
  -- '/encounter-details?encounterId=...'. Stored rather than derived so that
  -- adding a source does not require the client to learn a new routing rule.
  action_route  text,

  -- Idempotency. Every producer states what makes its notification unique;
  -- re-running a trigger, or a future cron sweep, then cannot duplicate an
  -- alert. See notify_users(), which appends the recipient id.
  dedupe_key    text        not null,

  created_at    timestamptz not null default now(),
  read_at       timestamptz
);

comment on table public.notifications is
  'Per-recipient staff notification inbox. Written only by SECURITY DEFINER '
  'producers such as notify_users(); recipients may update read_at and nothing else.';

create unique index if not exists notifications_dedupe_key_idx
  on public.notifications (dedupe_key);

create index if not exists notifications_inbox_idx
  on public.notifications (recipient_id, created_at desc);

create index if not exists notifications_unread_idx
  on public.notifications (recipient_id)
  where read_at is null;

-- ---------------------------------------------------------------------------
-- 2. RLS: your own inbox, and only the read receipt is yours to change.
--
--    Row visibility is RLS's job; which *columns* may be written is not
--    something RLS can express, so the update privilege is granted on read_at
--    alone. Without that column list a recipient could rewrite the title,
--    body or severity of an alert addressed to them - i.e. quietly downgrade
--    an urgent result in their own inbox.
--
--    There is no insert policy and no insert grant, deliberately: a client
--    that can forge a notification can forge a lab result announcement.
-- ---------------------------------------------------------------------------
alter table public.notifications enable row level security;

drop policy if exists notifications_select on public.notifications;
create policy notifications_select on public.notifications
  for select using (recipient_id = auth.uid());

drop policy if exists notifications_update on public.notifications;
create policy notifications_update on public.notifications
  for update using (recipient_id = auth.uid())
  with check (recipient_id = auth.uid());

-- Revoke first, then grant back exactly what is wanted. Supabase's default
-- privileges hand `authenticated` full table rights on new tables in `public`,
-- and a table-level UPDATE already held would make the column list below
-- decorative - a recipient could still rewrite the title and severity of an
-- alert addressed to them.
revoke all on public.notifications from anon, authenticated;
grant select on public.notifications to authenticated;
grant update (read_at) on public.notifications to authenticated;

-- Realtime: membership in the publication is what makes .stream() live. RLS
-- still applies to replicated rows, so a subscriber receives only their own
-- inbox. See 20260822200000_enable_realtime.sql.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'notifications'
  ) then
    alter publication supabase_realtime add table public.notifications;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- 3. Producer helpers.
-- ---------------------------------------------------------------------------

-- actions.requested_by_id is `text`, and 20260902220000 backfilled it from the
-- old free-text `requested_by` column - so historic rows hold names such as
-- 'Dr Sarah', not uuids. Cast defensively rather than letting a legacy row
-- abort the clinical write the trigger hangs off.
create or replace function public.try_uuid(p_value text)
returns uuid
language plpgsql
immutable
as $$
begin
  return p_value::uuid;
exception when others then
  return null;
end;
$$;

comment on function public.try_uuid(text) is
  'Casts text to uuid, returning null instead of raising. For legacy columns '
  'that hold either an id or a name.';

-- Active staff whose role grants a permission.
--
-- Admins are deliberately NOT folded in, even though has_permission() returns
-- true for them on everything. That bypass is right for authorization - an
-- admin may do anything - and wrong for addressing: it would put every lab
-- order raised in the hospital into the administrator's inbox.
create or replace function public.users_with_permission(p_perm text)
returns uuid[]
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(array_agg(p.id), '{}'::uuid[])
    from public.profiles p
    join public.roles r on r.id = p.role
   where p.is_active
     and p_perm = any (r.permissions);
$$;

-- Fan out one event to many recipients.
--
-- Returns the number of rows actually inserted, so a producer can tell
-- "nobody to tell" from "told four people" - a lab order that notifies zero
-- technicians is a staffing or permissions problem worth being able to see.
create or replace function public.notify_users(
  p_recipients    uuid[],
  p_category      text,
  p_severity      text,
  p_title         text,
  p_body          text,
  p_dedupe_suffix text,
  p_patient_id    uuid    default null,
  p_encounter_id  uuid    default null,
  p_source_table  text    default null,
  p_source_id     uuid    default null,
  p_action_route  text    default null
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_inserted integer;
begin
  insert into public.notifications (
    recipient_id, category, severity, title, body,
    patient_id, encounter_id, source_table, source_id, action_route, dedupe_key
  )
  select
    p.id, p_category, p_severity, p_title, p_body,
    p_patient_id, p_encounter_id, p_source_table, p_source_id, p_action_route,
    p_category || ':' || p_dedupe_suffix || ':' || p.id::text
  from unnest(p_recipients) as r (id)
  join public.profiles p on p.id = r.id
  where p.is_active
    -- Never tell someone what they just did themselves. auth.uid() is null
    -- under a future cron sweep, which is fine: then nobody is excluded.
    and (auth.uid() is null or p.id <> auth.uid())
  on conflict (dedupe_key) do nothing;

  get diagnostics v_inserted = row_count;
  return v_inserted;
end;
$$;

comment on function public.notify_users is
  'Fan-out-on-write helper. Skips inactive staff and the acting user, and is '
  'idempotent on (category, dedupe suffix, recipient).';

-- ---------------------------------------------------------------------------
-- 4. First event source: the laboratory / radiology order lifecycle.
--
--    Two directions, because the round trip is what makes the inbox useful on
--    day one:
--      order placed  -> the department that fulfils it
--      result posted -> the clinician who ordered it
--
--    Both hang off `actions`. Medication is excluded at the table level
--    (actions_category_not_medication) and the other nine categories are left
--    to later phases.
-- ---------------------------------------------------------------------------
create or replace function public.notify_on_action_lifecycle()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_patient  text;
  v_label    text;
  v_perm     text;
  v_orderer  uuid;
  v_severity text;
  v_old      text;
  v_new      text;
begin
  if new.category not in ('laboratory', 'radiology') then
    return new;
  end if;

  select name into v_patient from public.patients where id = new.patient_id;
  v_patient := coalesce(v_patient, 'a patient');

  if new.category = 'laboratory' then
    v_label := 'Lab';
    v_perm  := 'enter_lab_results';
  else
    v_label := 'Imaging';
    v_perm  := 'upload_imaging';
  end if;

  -- Urgency carries through to the inbox. 'critical' is reserved for the
  -- acknowledgement-required alerts of a later phase, so the ceiling here is
  -- 'warning': a stat order is urgent, but it is not an unacknowledged
  -- critical potassium.
  v_severity := case
    when new.priority in ('stat', 'emergency', 'urgent') then 'warning'
    else 'info'
  end;

  -- A. Order placed -> whoever fulfils that department's work.
  if tg_op = 'INSERT' then
    perform public.notify_users(
      p_recipients    => public.users_with_permission(v_perm),
      p_category      => case new.category
                           when 'laboratory' then 'lab_order'
                           else 'radiology_order'
                         end,
      p_severity      => v_severity,
      p_title         => v_label || ' request: ' || new.title,
      p_body          => 'For ' || v_patient || ' - ' || new.priority::text || ' priority.',
      p_dedupe_suffix => new.id::text,
      p_patient_id    => new.patient_id,
      p_encounter_id  => new.encounter_id,
      p_source_table  => 'actions',
      p_source_id     => new.id,
      p_action_route  => case new.category
                           when 'laboratory' then '/lab-portal'
                           else '/radiology-portal'
                         end
    );
    return new;
  end if;

  -- B. Result posted -> the clinician who ordered it.
  --
  -- Fires on the transition into a terminal status, not on every update, so
  -- that correcting a report afterwards does not re-alert. The dedupe suffix
  -- is the action id alone for the same reason: one "your result is back" per
  -- order.
  v_old := lower(coalesce(old.status, ''));
  v_new := lower(coalesce(new.status, ''));

  if v_new in ('completed', 'reported', 'reviewed') and v_old <> v_new then
    v_orderer := public.try_uuid(new.requested_by_id);
    if v_orderer is null then
      return new;
    end if;

    perform public.notify_users(
      p_recipients    => array[v_orderer],
      p_category      => case new.category
                           when 'laboratory' then 'lab_result'
                           else 'radiology_result'
                         end,
      p_severity      => v_severity,
      p_title         => v_label || ' result ready: ' || new.title,
      p_body          => v_patient || ' - ' || new.title || ' is ' || v_new || '.',
      p_dedupe_suffix => new.id::text,
      p_patient_id    => new.patient_id,
      p_encounter_id  => new.encounter_id,
      p_source_table  => 'actions',
      p_source_id     => new.id,
      p_action_route  => '/encounter-details?encounterId=' || new.encounter_id::text
    );
  end if;

  return new;
end;
$$;

drop trigger if exists actions_notify_lifecycle on public.actions;
create trigger actions_notify_lifecycle
  after insert or update of status on public.actions
  for each row
  execute function public.notify_on_action_lifecycle();

-- A notification must never be the reason a clinical write fails, so nothing
-- in the function above raises: the uuid cast is guarded, the fan-out swallows
-- key conflicts, and an empty recipient list is a no-op rather than an error.
