-- Migration: 20260922900000_admin_bypass_opt_in.sql
-- Description: Admin stops bypassing permission checks and starts holding
-- permissions, like every other role.
--
-- has_permission() has short-circuited role 'admin' to true since dynamic
-- RBAC arrived in 20260904000000. It made sense as a bootstrap: roles had
-- just become rows, and somebody had to be able to fix a misconfigured
-- system. It has since become the widest implicit grant in the schema -- a
-- rule that cannot be seen on the roles screen, cannot be narrowed for one
-- permission, and cannot be audited, because there is nothing to audit. The
-- MHPSS seal had to route around it with has_permission_strict() precisely
-- because there was no way to say "not this one".
--
-- After this, "admin may do X" is a row. It shows up on the roles screen, it
-- can be revoked for one permission without touching the rest, and a change
-- to it is a change somebody made rather than a branch nobody reads.
--
-- BEHAVIOUR-PRESERVING, EXCEPT WHERE IT IS MEANT NOT TO BE
--
-- Checked rather than assumed. Forty-one distinct permissions are enforced
-- in SQL across these migrations; the seeded admin role already held every
-- one of them except three:
--
--   declare_mci      granted below
--   merge_patient    granted below
--   read_mhpss_note  deliberately NOT granted -- the one real change
--
-- So an administrator loses exactly one capability here, and it is the one
-- the seal exists to deny them.
--
-- WHAT IS NOT TOUCHED
--
-- is_admin() stays, and so do the fifty-eight policies that use it. Those ask
-- "is this person an administrator", which is a different question from "may
-- they do X" and is the right one for managing roles, profiles and users.
-- This migration only stops the second question silently answering itself.
--
-- has_permission_strict() also stays, with its own body rather than becoming
-- a wrapper. That duplication is now deliberate: if a future migration
-- re-adds a convenience bypass to has_permission(), the seal must not follow
-- it. A wrapper would.
--
-- DATABASE IMPACT
--   roles                 admin gains declare_mci and merge_patient
--   fn has_permission     create or replace: admin short-circuit removed
--   fn has_permission_strict  unchanged; comment updated
--   fn is_admin           unchanged
--   schema                no change
--   RLS                   no policy edited; admin now needs the permission
--   data migration        idempotent grant, re-runnable
--   breaking              admin loses read_mhpss_note, by design

-- ---------------------------------------------------------------------------
-- 1. Grant admin what the bypass was covering
--
-- Before removing the branch, not after: between the two statements an
-- administrator would otherwise be unable to declare an incident or merge a
-- casualty record, and these run in one transaction so there is no window at
-- all.
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['declare_mci', 'merge_patient']) as code
),
updated_at = now()
where id = 'admin';

-- ---------------------------------------------------------------------------
-- 2. The check itself
-- ---------------------------------------------------------------------------
create or replace function public.has_permission(p_perm text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_role  text;
  v_perms text[];
begin
  select role into v_role from public.profiles where id = auth.uid();
  if v_role is null then
    return false;
  end if;

  -- No admin branch. Administering a system is a role somebody holds, not a
  -- permission it implies; if an administrator should be able to do a thing,
  -- the roles screen is where that is said. See the header.

  select permissions into v_perms from public.roles where id = v_role;
  return p_perm = any (v_perms);
end;
$$;

comment on function public.has_permission(text) is
  'Whether the current user holds a permission. No role bypasses this: '
  'admin holds what it holds, on the roles screen, like everybody else.';

comment on function public.has_permission_strict(text) is
  'Kept distinct from has_permission() on purpose, with its own body rather '
  'than as a wrapper: if a convenience bypass is ever re-added there, the '
  'MHPSS seal must not inherit it.';

-- ---------------------------------------------------------------------------
-- 3. Assertions
--
-- Fail the migration rather than deploy an administrator who cannot run the
-- hospital, or one who can read a counselling note.
-- ---------------------------------------------------------------------------
do $$
declare
  v_missing text[];
begin
  select array_agg(p order by p) into v_missing
  from unnest(array[
    'declare_mci', 'merge_patient', 'manage_users', 'manage_roles',
    'configure_facility', 'view_audit_logs', 'create_encounter',
    'access_lab_portal', 'access_blood_bank', 'prescribe_medication'
  ]) as p
  where not exists (
    select 1 from public.roles
     where id = 'admin' and permissions @> array[p]
  );

  if v_missing is not null then
    raise exception
      'admin no longer holds: %. The bypass has been removed, so every '
      'permission an administrator needs must be granted explicitly.',
      array_to_string(v_missing, ', ');
  end if;

  if exists (
    select 1 from public.roles
     where id = 'admin' and permissions @> array['read_mhpss_note']
  ) then
    raise exception
      'admin holds read_mhpss_note. Administering a hospital is not '
      'counselling in it.';
  end if;

  if position('''admin''' in (
       select prosrc from pg_proc where proname = 'has_permission'
     )) > 0 then
    raise exception
      'has_permission() still names role admin. The bypass is what this '
      'migration exists to remove.';
  end if;
end $$;
