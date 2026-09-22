-- Migration: 20260922110000_therapy_roles.sql
-- Description: Seed the physiotherapist and MHPSS counsellor roles, and the
-- five permissions the two disciplines are gated on.
--
-- Four of these are ordinary operational permissions and behave like every
-- other one in the system. The fifth, read_mhpss_note, does not -- see the
-- warning in section 3, which is the whole reason this file needs prose.
--
-- DATABASE IMPACT
--   table public.roles   2 new rows; 4 permissions added to existing roles
--   schema               no change
--   RLS                  5 new permission strings become grantable
--   data migration       idempotent upsert / array_agg(distinct), re-runnable
--   breaking             no

-- ---------------------------------------------------------------------------
-- 1. The two new roles
--
-- is_system = false: unlike doctor or nurse, a deployment without a
-- physiotherapist or a counsellor should be able to delete these outright
-- rather than carry two roles nobody holds.
-- ---------------------------------------------------------------------------
insert into public.roles (id, name, description, is_system, permissions) values
  ('physiotherapist', 'Physiotherapist',
   'Rehabilitation assessment, treatment sessions and functional goals',
   false, array[
     'access_physio_portal', 'record_physio_session',
     'access_inpatient_portal', 'access_opd_portal',
     'enter_progress_note', 'create_encounter',
     'record_vitals'
   ]),
  ('mhpssCounsellor', 'MHPSS Counsellor',
   'Mental health and psychosocial support: contacts, risk, safety planning',
   false, array[
     'access_mhpss_portal', 'record_mhpss_session', 'read_mhpss_note',
     'access_inpatient_portal', 'access_opd_portal', 'access_er_portal',
     'enter_progress_note', 'create_encounter'
   ])
on conflict (id) do update set
  name        = excluded.name,
  description = excluded.description,
  permissions = excluded.permissions,
  is_system   = excluded.is_system;

-- ---------------------------------------------------------------------------
-- 2. Doctors and surgeons read the physiotherapy caseload; they do not write it
--
-- Mirrors the access_blood_bank / manage_blood_bank split: a surgeon planning
-- a discharge needs to know whether the patient can climb the steps to their
-- shelter, without being able to author a rehabilitation record.
--
-- Deliberately NOT granted: access_mhpss_portal. The MHPSS caseload is not a
-- list every doctor should browse; what a treating clinician needs from it --
-- the risk level and the safety plan -- reaches them on the chart instead.
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['access_physio_portal']) as code
),
updated_at = now()
where id in ('doctor', 'surgeon');

-- ---------------------------------------------------------------------------
-- 3. Admin -- and the one permission it deliberately does NOT get
--
-- The convention in this repository is that admin holds the full permission
-- set (see 20260907182310_perioperative_nursing_permission.sql, section 2),
-- and has_permission() short-circuits role 'admin' to true regardless, so for
-- the four operational permissions below the grant is a formality that keeps
-- the roles screen honest.
--
-- read_mhpss_note is different, and its absence here is the design, not an
-- oversight. It is checked with has_permission_strict(), which has no admin
-- short-circuit. The hospital administrator, the IT focal point and the data
-- manager all carry 'admin' in practice; a seal the sysadmin transparently
-- reads is a seal the patient has been misled about. Administering a hospital
-- is not counselling in it.
--
-- If the MHPSS supervisor genuinely also holds admin, grant read_mhpss_note on
-- the admin ROW explicitly from the roles screen. That is a deliberate, local,
-- auditable act by a named person -- which is exactly the property that a
-- blanket short-circuit destroys.
--
-- Do not "fix" this by adding read_mhpss_note below.
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array[
    'access_physio_portal',
    'record_physio_session',
    'access_mhpss_portal',
    'record_mhpss_session'
  ]) as code
),
updated_at = now()
where id = 'admin';

-- ---------------------------------------------------------------------------
-- 4. Sanity checks
--
-- Fail the migration rather than deploy a discipline whose own role cannot
-- reach its own caseload -- or an admin that silently acquired the seal.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from public.roles
    where id = 'physiotherapist'
      and permissions @> array['access_physio_portal', 'record_physio_session']
  ) then
    raise exception 'physiotherapist role cannot reach the physiotherapy caseload';
  end if;

  if not exists (
    select 1 from public.roles
    where id = 'mhpssCounsellor'
      and permissions @> array['access_mhpss_portal', 'record_mhpss_session', 'read_mhpss_note']
  ) then
    raise exception 'mhpssCounsellor role cannot reach its own records';
  end if;

  if exists (
    select 1 from public.roles
    where id = 'admin' and permissions @> array['read_mhpss_note']
  ) then
    raise exception
      'admin holds read_mhpss_note. Administering a hospital is not '
      'counselling in it -- see section 3 of this migration.';
  end if;
end $$;
