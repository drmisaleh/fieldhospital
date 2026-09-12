-- Migration: 20260912500000_staff_badges_and_pins.sql
-- Description: Printed staff badges and personal PINs, so a shared ward tablet
--   can change who is signed in without closing the chart it is showing.
--   See docs/shared-device-auth-design.md.
--
-- Three tables, none of them reachable from the client:
--   * staff_credentials  - one bcrypt PIN per staff member, with lockout state
--   * staff_badges       - printed badges; only hashes of their secrets are kept
--   * badge_auth_attempts - a per-minute rate-limit ledger for the edge function
--
-- Every read and write goes through a SECURITY DEFINER function. The ones a
-- signed-in user may call are granted to `authenticated` and check
-- has_permission() themselves; the ones the badge-auth edge function calls are
-- granted to `service_role` only, because they run before anyone is signed in.
--
-- pgcrypto lives in the `extensions` schema on hosted Supabase, so every
-- function here puts it on its search_path rather than qualifying each call.

-- ---------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------
create sequence if not exists public.staff_badge_no_seq start 1;

create table if not exists public.staff_credentials (
  user_id          uuid primary key references public.profiles (id) on delete cascade,
  pin_hash         text not null,
  pin_length       smallint not null check (pin_length between 4 and 6),
  pin_set_at       timestamptz not null default now(),
  -- Set when an administrator issues a temporary PIN; cleared by set_my_pin.
  must_change_pin  boolean not null default false,
  failed_attempts  int not null default 0,
  -- How many times this PIN has been locked since its last success. Each
  -- lockout doubles the next one.
  lockouts         int not null default 0,
  locked_until     timestamptz,
  last_success_at  timestamptz,
  updated_at       timestamptz not null default now()
);

comment on table public.staff_credentials is
  'Personal PIN for badge sign-in on shared devices. Only reachable through SECURITY DEFINER functions.';

create table if not exists public.staff_badges (
  id                uuid primary key default gen_random_uuid(),
  user_id           uuid not null references public.profiles (id) on delete cascade,
  -- Printed in clear under the QR. An index, not a secret.
  badge_no          text not null unique,
  -- sha256 of the 256-bit token in the QR code. The token itself is returned
  -- once, by issue_badge, for printing, and never stored.
  token_hash        text not null unique,
  -- sha256 of the 8-character backup code printed on the badge, used when the
  -- camera cannot read the QR. Typed together with badge_no.
  manual_code_hash  text not null,
  issued_by         uuid references public.profiles (id) on delete set null,
  issued_at         timestamptz not null default now(),
  revoked_at        timestamptz,
  revoked_by        uuid references public.profiles (id) on delete set null,
  revoke_reason     text,
  label             text
);

create unique index if not exists staff_badges_one_active
  on public.staff_badges (user_id) where revoked_at is null;

comment on table public.staff_badges is
  'Printed staff badges. At most one active per person; reissuing revokes the old one.';

create table if not exists public.badge_auth_attempts (
  id            bigint generated always as identity primary key,
  key           text not null,
  attempted_at  timestamptz not null default now()
);

create index if not exists badge_auth_attempts_key_idx
  on public.badge_auth_attempts (key, attempted_at desc);

alter table public.staff_credentials enable row level security;
alter table public.staff_badges enable row level security;
alter table public.badge_auth_attempts enable row level security;

-- No policies on any of the three: with RLS on and no policy, the client
-- roles see nothing. Revoke the table privileges too, so that stays true even
-- if a permissive policy is added later by mistake.
revoke all on public.staff_credentials from anon, authenticated;
revoke all on public.staff_badges from anon, authenticated;
revoke all on public.badge_auth_attempts from anon, authenticated;
revoke all on sequence public.staff_badge_no_seq from anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Internal helpers
-- ---------------------------------------------------------------------------

-- Writes one audit_events row about a staff member's credentials. Actor
-- defaults to the caller; the edge-function paths pass one explicitly because
-- nobody is signed in when a badge is scanned.
create or replace function public._credential_audit(
  p_user_id    uuid,
  p_action     text,
  p_reason     text,
  p_changes    jsonb default null,
  p_actor_id   text default null,
  p_actor_name text default null
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_actor text := coalesce(p_actor_id, auth.uid()::text, '');
  v_name  text := p_actor_name;
begin
  if v_name is null and v_actor <> '' then
    select name into v_name from public.profiles where id::text = v_actor;
  end if;

  insert into public.audit_events
    (entity_type, entity_id, event_id, occurred_at, user_id, user_name, action, reason, changes)
  values
    ('staff_credentials', p_user_id::text, gen_random_uuid()::text, now(),
     v_actor, coalesce(v_name, ''), p_action, p_reason, p_changes);
end;
$$;

-- Null when the PIN is acceptable, otherwise the reason it is not. Mirrored in
-- Dart by PinPolicy.validate so the form can say so before the round trip.
create or replace function public._pin_problem(p_pin text)
returns text
language sql
immutable
as $$
  select case
    when p_pin is null or p_pin !~ '^[0-9]{4,6}$'
      then 'A PIN is 4 to 6 digits.'
    when p_pin ~ '^(.)\1+$'
      then 'A PIN cannot be one digit repeated.'
    when position(p_pin in '0123456789') > 0 or position(p_pin in '9876543210') > 0
      then 'A PIN cannot be a straight run of digits.'
  end
$$;

-- Records an attempt against [p_key] and says whether the key had already
-- used its [p_limit] attempts in the last minute. Prunes the ledger now and
-- then, so it needs no scheduled job.
create or replace function public._badge_rate_limited(p_key text, p_limit int)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_count int;
begin
  select count(*) into v_count
    from public.badge_auth_attempts
   where key = p_key
     and attempted_at > now() - interval '1 minute';

  insert into public.badge_auth_attempts (key) values (p_key);

  if random() < 0.01 then
    delete from public.badge_auth_attempts where attempted_at < now() - interval '1 day';
  end if;

  return v_count >= p_limit;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Functions for signed-in users
-- ---------------------------------------------------------------------------

-- Sets or changes the caller's PIN. Changing needs the current PIN, except
-- when an administrator has issued a temporary one.
create or replace function public.set_my_pin(p_current_pin text, p_new_pin text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_uid     uuid := auth.uid();
  v_row     public.staff_credentials;
  v_had_pin boolean;
  v_problem text;
begin
  if v_uid is null then
    raise exception 'You must be signed in to set a PIN.' using errcode = '28000';
  end if;

  v_problem := public._pin_problem(p_new_pin);
  if v_problem is not null then
    raise exception '%', v_problem using errcode = '22023';
  end if;

  select * into v_row from public.staff_credentials where user_id = v_uid for update;
  v_had_pin := found;

  if v_had_pin and not v_row.must_change_pin then
    if p_current_pin is null or crypt(p_current_pin, v_row.pin_hash) <> v_row.pin_hash then
      raise exception 'Your current PIN is incorrect.' using errcode = '28P01';
    end if;
    if crypt(p_new_pin, v_row.pin_hash) = v_row.pin_hash then
      raise exception 'The new PIN must differ from the current one.' using errcode = '22023';
    end if;
  end if;

  insert into public.staff_credentials
    (user_id, pin_hash, pin_length, pin_set_at, must_change_pin,
     failed_attempts, lockouts, locked_until, updated_at)
  values
    (v_uid, crypt(p_new_pin, gen_salt('bf', 10)), length(p_new_pin), now(), false,
     0, 0, null, now())
  on conflict (user_id) do update set
    pin_hash        = excluded.pin_hash,
    pin_length      = excluded.pin_length,
    pin_set_at      = excluded.pin_set_at,
    must_change_pin = false,
    failed_attempts = 0,
    lockouts        = 0,
    locked_until    = null,
    updated_at      = now();

  perform public._credential_audit(
    v_uid, 'pin_set', case when v_had_pin then 'PIN changed' else 'PIN set' end);
end;
$$;

-- Issues a random temporary 6-digit PIN and returns it once. The staff member
-- must replace it after their next sign-in.
create or replace function public.admin_reset_pin(p_user_id uuid)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_bytes bytea;
  v_pin   text;
begin
  if not public.has_permission('manage_users') then
    raise exception 'You do not have permission to manage staff credentials.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles where id = p_user_id) then
    raise exception 'Staff member not found.' using errcode = 'P0002';
  end if;

  loop
    v_bytes := gen_random_bytes(4);
    v_pin := lpad(((get_byte(v_bytes, 0)::bigint << 24
                  | get_byte(v_bytes, 1)::bigint << 16
                  | get_byte(v_bytes, 2)::bigint << 8
                  | get_byte(v_bytes, 3)::bigint) % 1000000)::text, 6, '0');
    exit when public._pin_problem(v_pin) is null;
  end loop;

  insert into public.staff_credentials
    (user_id, pin_hash, pin_length, pin_set_at, must_change_pin,
     failed_attempts, lockouts, locked_until, updated_at)
  values
    (p_user_id, crypt(v_pin, gen_salt('bf', 10)), 6, now(), true, 0, 0, null, now())
  on conflict (user_id) do update set
    pin_hash        = excluded.pin_hash,
    pin_length      = 6,
    pin_set_at      = now(),
    must_change_pin = true,
    failed_attempts = 0,
    lockouts        = 0,
    locked_until    = null,
    updated_at      = now();

  perform public._credential_audit(p_user_id, 'pin_reset', 'Temporary PIN issued');
  return v_pin;
end;
$$;

-- Issues a new badge, revoking the current one, and returns its secrets once
-- for printing: the QR token and the backup code.
create or replace function public.issue_badge(p_user_id uuid, p_label text default null)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  -- No 0/O, 1/I/L: the backup code is read off a card and typed by hand.
  c_alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  v_active   boolean;
  v_prev_no  text;
  v_token    text;
  v_code     text := '';
  v_bytes    bytea;
  v_no       text;
  v_id       uuid;
  v_at       timestamptz := now();
  i          int;
begin
  if not public.has_permission('manage_users') then
    raise exception 'You do not have permission to issue badges.' using errcode = '42501';
  end if;

  select is_active into v_active from public.profiles where id = p_user_id;
  if not found then
    raise exception 'Staff member not found.' using errcode = 'P0002';
  end if;
  if not v_active then
    raise exception 'Cannot issue a badge to a disabled account.' using errcode = '22023';
  end if;

  update public.staff_badges
     set revoked_at = v_at,
         revoked_by = auth.uid(),
         revoke_reason = 'Replaced by a new badge'
   where user_id = p_user_id
     and revoked_at is null
  returning badge_no into v_prev_no;

  v_token := rtrim(translate(encode(gen_random_bytes(32), 'base64'), '+/', '-_'), '=');

  v_bytes := gen_random_bytes(8);
  for i in 0..7 loop
    v_code := v_code || substr(c_alphabet, (get_byte(v_bytes, i) % length(c_alphabet)) + 1, 1);
  end loop;

  v_no := 'B-' || lpad(nextval('public.staff_badge_no_seq')::text, 4, '0');

  insert into public.staff_badges
    (user_id, badge_no, token_hash, manual_code_hash, issued_by, issued_at, label)
  values
    (p_user_id, v_no,
     encode(digest(v_token, 'sha256'), 'hex'),
     encode(digest(v_code, 'sha256'), 'hex'),
     auth.uid(), v_at, nullif(trim(p_label), ''))
  returning id into v_id;

  perform public._credential_audit(
    p_user_id, 'badge_issued',
    case when v_prev_no is null then 'Badge issued' else 'Badge reissued' end,
    jsonb_build_object('badge', jsonb_build_object('from', v_prev_no, 'to', v_no)));

  return jsonb_build_object(
    'badgeId', v_id,
    'badgeNo', v_no,
    'token', v_token,
    'manualCode', v_code,
    'issuedAt', v_at,
    'userId', p_user_id);
end;
$$;

create or replace function public.revoke_badge(p_badge_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_user uuid;
  v_no   text;
begin
  if not public.has_permission('manage_users') then
    raise exception 'You do not have permission to revoke badges.' using errcode = '42501';
  end if;
  if nullif(trim(p_reason), '') is null then
    raise exception 'Give a reason for revoking the badge.' using errcode = '22023';
  end if;

  update public.staff_badges
     set revoked_at = now(),
         revoked_by = auth.uid(),
         revoke_reason = trim(p_reason)
   where id = p_badge_id
     and revoked_at is null
  returning user_id, badge_no into v_user, v_no;

  if v_user is null then
    raise exception 'Badge not found, or already revoked.' using errcode = 'P0002';
  end if;

  perform public._credential_audit(
    v_user, 'badge_revoked', trim(p_reason),
    jsonb_build_object('badge', jsonb_build_object('from', v_no, 'to', 'Revoked')));
end;
$$;

create or replace function public.unlock_staff_pin(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if not public.has_permission('manage_users') then
    raise exception 'You do not have permission to manage staff credentials.' using errcode = '42501';
  end if;

  update public.staff_credentials
     set failed_attempts = 0,
         lockouts = 0,
         locked_until = null,
         updated_at = now()
   where user_id = p_user_id;

  if not found then
    raise exception 'This staff member has no PIN.' using errcode = 'P0002';
  end if;

  perform public._credential_audit(p_user_id, 'pin_unlocked', 'PIN lockout cleared');
end;
$$;

-- The caller's own badge and PIN state, without any hash.
create or replace function public.my_credential_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_uid    uuid := auth.uid();
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'Not signed in.' using errcode = '28000';
  end if;

  select jsonb_build_object(
           'hasPin', c.user_id is not null,
           'pinLength', c.pin_length,
           'mustChangePin', coalesce(c.must_change_pin, false),
           'lockedUntil', case when c.locked_until > now() then c.locked_until end,
           'badgeId', b.id,
           'badgeNo', b.badge_no,
           'badgeIssuedAt', b.issued_at)
    into v_result
    from (select v_uid as uid) me
    left join public.staff_credentials c on c.user_id = me.uid
    left join public.staff_badges b on b.user_id = me.uid and b.revoked_at is null;

  return v_result;
end;
$$;

-- Badge and PIN state for every staff member, for the admin directory.
create or replace function public.staff_credential_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
begin
  if not public.has_permission('manage_users') then
    raise exception 'You do not have permission to view staff credentials.' using errcode = '42501';
  end if;

  return (
    select coalesce(jsonb_agg(jsonb_build_object(
             'userId', p.id,
             'hasPin', c.user_id is not null,
             'mustChangePin', coalesce(c.must_change_pin, false),
             'lockedUntil', case when c.locked_until > now() then c.locked_until end,
             'failedAttempts', coalesce(c.failed_attempts, 0),
             'lastSuccessAt', c.last_success_at,
             'badgeId', b.id,
             'badgeNo', b.badge_no,
             'badgeIssuedAt', b.issued_at)), '[]'::jsonb)
      from public.profiles p
      left join public.staff_credentials c on c.user_id = p.id
      left join public.staff_badges b on b.user_id = p.id and b.revoked_at is null
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Functions for the badge-auth edge function (service_role only)
-- ---------------------------------------------------------------------------

-- Who a badge belongs to. Accepts either the QR token's hash, or the printed
-- badge number with the backup code's hash.
create or replace function public.badge_resolve(
  p_token_hash text,
  p_badge_no   text,
  p_code_hash  text,
  p_device_id  text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_badge public.staff_badges;
  v_prof  public.profiles;
  v_cred  public.staff_credentials;
begin
  if public._badge_rate_limited('d:' || coalesce(nullif(p_device_id, ''), '?'), 30) then
    return jsonb_build_object('status', 'rate_limited');
  end if;

  if p_token_hash is not null then
    select * into v_badge from public.staff_badges where token_hash = p_token_hash;
  elsif p_badge_no is not null and p_code_hash is not null then
    select * into v_badge from public.staff_badges
     where badge_no = upper(trim(p_badge_no)) and manual_code_hash = p_code_hash;
  end if;

  if v_badge.id is null then
    return jsonb_build_object('status', 'badge_unknown');
  end if;
  if v_badge.revoked_at is not null then
    return jsonb_build_object('status', 'badge_revoked', 'badgeNo', v_badge.badge_no);
  end if;

  select * into v_prof from public.profiles where id = v_badge.user_id;
  if v_prof.id is null or not v_prof.is_active then
    return jsonb_build_object('status', 'account_disabled', 'badgeNo', v_badge.badge_no);
  end if;

  select * into v_cred from public.staff_credentials where user_id = v_badge.user_id;

  return jsonb_build_object(
    'status', 'ok',
    'userId', v_prof.id,
    'badgeNo', v_badge.badge_no,
    'name', v_prof.name,
    'role', v_prof.role,
    'roleName', (select name from public.roles where id = v_prof.role),
    'photoUrl', v_prof.photo_url,
    'hasPin', v_cred.user_id is not null,
    'pinLength', v_cred.pin_length,
    'mustChangePin', coalesce(v_cred.must_change_pin, false),
    'lockedUntil', case when v_cred.locked_until > now() then v_cred.locked_until end);
end;
$$;

-- Checks a PIN against a badge, in one transaction with the lockout counters.
-- Never raises for a wrong PIN: an exception would roll the counter back.
create or replace function public.badge_verify_pin(
  p_token_hash text,
  p_badge_no   text,
  p_code_hash  text,
  p_pin        text,
  p_device_id  text
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  c_max_failures constant int := 5;
  v_identity jsonb;
  v_user     uuid;
  v_cred     public.staff_credentials;
  v_failed   int;
  v_lockouts int;
  v_until    timestamptz;
  v_device   text := coalesce(nullif(p_device_id, ''), 'unknown device');
begin
  v_identity := public.badge_resolve(p_token_hash, p_badge_no, p_code_hash, p_device_id);
  if v_identity->>'status' <> 'ok' then
    return v_identity;
  end if;
  v_user := (v_identity->>'userId')::uuid;

  if public._badge_rate_limited('u:' || v_user, 10) then
    return jsonb_build_object('status', 'rate_limited');
  end if;

  -- Row lock: two tablets guessing at once must not both see the same count.
  select * into v_cred from public.staff_credentials where user_id = v_user for update;
  if not found then
    return jsonb_build_object('status', 'pin_not_set');
  end if;
  if v_cred.locked_until > now() then
    return jsonb_build_object('status', 'locked', 'lockedUntil', v_cred.locked_until);
  end if;

  if p_pin is not null and crypt(p_pin, v_cred.pin_hash) = v_cred.pin_hash then
    update public.staff_credentials
       set failed_attempts = 0,
           lockouts = 0,
           locked_until = null,
           last_success_at = now(),
           updated_at = now()
     where user_id = v_user;

    return v_identity || jsonb_build_object(
      'email', (select email from auth.users where id = v_user));
  end if;

  v_failed := v_cred.failed_attempts + 1;

  if v_failed >= c_max_failures then
    v_lockouts := v_cred.lockouts + 1;
    v_until := now() + least(interval '15 minutes' * power(2, v_lockouts - 1), interval '24 hours');
    update public.staff_credentials
       set failed_attempts = 0,
           lockouts = v_lockouts,
           locked_until = v_until,
           updated_at = now()
     where user_id = v_user;

    perform public._credential_audit(
      v_user, 'pin_locked',
      format('Locked after %s incorrect PINs on %s', c_max_failures, v_device),
      null, '', 'Shared device ' || v_device);

    return jsonb_build_object('status', 'locked', 'lockedUntil', v_until);
  end if;

  update public.staff_credentials
     set failed_attempts = v_failed,
         updated_at = now()
   where user_id = v_user;

  perform public._credential_audit(
    v_user, 'badge_auth_failed',
    format('Incorrect PIN on %s', v_device),
    null, '', 'Shared device ' || v_device);

  return jsonb_build_object('status', 'pin_incorrect', 'attemptsLeft', c_max_failures - v_failed);
end;
$$;

-- Written by the edge function once the new session exists, so the trail
-- records switches that happened rather than PINs that merely matched.
create or replace function public.badge_record_switch(
  p_user_id          uuid,
  p_previous_user_id uuid,
  p_device_id        text,
  p_badge_no         text
)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_name      text;
  v_prev_name text;
  v_device    text := coalesce(nullif(p_device_id, ''), 'unknown device');
begin
  select name into v_name from public.profiles where id = p_user_id;
  select name into v_prev_name from public.profiles where id = p_previous_user_id;

  perform public._credential_audit(
    p_user_id,
    case when p_previous_user_id is null then 'badge_sign_in'
         when p_previous_user_id = p_user_id then 'badge_unlock'
         else 'user_switched' end,
    format('Badge %s on %s', coalesce(p_badge_no, '?'), v_device),
    case when p_previous_user_id is null or p_previous_user_id = p_user_id then null
         else jsonb_build_object('activeUser', jsonb_build_object('from', v_prev_name, 'to', v_name))
    end,
    p_user_id::text, v_name);
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Grants. Postgres grants EXECUTE to PUBLIC by default; take it back.
-- ---------------------------------------------------------------------------
revoke execute on function public._credential_audit(uuid, text, text, jsonb, text, text) from public, anon, authenticated;
revoke execute on function public._badge_rate_limited(text, int) from public, anon, authenticated;

revoke execute on function public.set_my_pin(text, text) from public, anon;
revoke execute on function public.admin_reset_pin(uuid) from public, anon;
revoke execute on function public.issue_badge(uuid, text) from public, anon;
revoke execute on function public.revoke_badge(uuid, text) from public, anon;
revoke execute on function public.unlock_staff_pin(uuid) from public, anon;
revoke execute on function public.my_credential_status() from public, anon;
revoke execute on function public.staff_credential_overview() from public, anon;
grant execute on function public.set_my_pin(text, text) to authenticated;
grant execute on function public.admin_reset_pin(uuid) to authenticated;
grant execute on function public.issue_badge(uuid, text) to authenticated;
grant execute on function public.revoke_badge(uuid, text) to authenticated;
grant execute on function public.unlock_staff_pin(uuid) to authenticated;
grant execute on function public.my_credential_status() to authenticated;
grant execute on function public.staff_credential_overview() to authenticated;

revoke execute on function public.badge_resolve(text, text, text, text) from public, anon, authenticated;
revoke execute on function public.badge_verify_pin(text, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.badge_record_switch(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.badge_resolve(text, text, text, text) to service_role;
grant execute on function public.badge_verify_pin(text, text, text, text, text) to service_role;
grant execute on function public.badge_record_switch(uuid, uuid, text, text) to service_role;
