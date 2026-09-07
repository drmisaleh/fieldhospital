-- Migration: 20260907182310_perioperative_nursing_permission.sql
-- Description: Add the edit_perioperative_nursing permission, and grant the
-- nurse role the perioperative access it was missing.
--
-- The dossier gates each module on the discipline that performs it. Four of
-- those permissions already existed (edit_surgical_checklist,
-- edit_anesthesia_record, edit_operative_note, manage_pacu) but nothing
-- covered the intra-op nursing record and the surgical count sheet, which the
-- scrub and circulating nurse own.
--
-- The nurse role could not open the OT portal at all, so the people who
-- perform the count could not document it. That is the gap this closes.
--
-- Deliberately NOT changed: edit_anesthesia_record stays with anesthetist (and
-- admin). The anesthesia chart has an owning role already; widening it to
-- doctor and surgeon would give three roles write access where the schema
-- intended one.

-- ---------------------------------------------------------------------------
-- 1. Nurse: the perioperative modules they actually perform
--
-- array_agg(distinct ...) makes this idempotent — re-running adds nothing and
-- leaves an already-granted role unchanged.
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(
    permissions || array[
      'access_ot_portal',
      'edit_surgical_checklist',
      'edit_perioperative_nursing'
    ]
  ) as code
),
updated_at = now()
where id = 'nurse';

-- ---------------------------------------------------------------------------
-- 2. Admin holds the full permission set by definition
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['edit_perioperative_nursing']) as code
),
updated_at = now()
where id = 'admin';

-- ---------------------------------------------------------------------------
-- 3. Sanity check
--
-- Fail the migration rather than deploy a dossier whose nursing module no role
-- can reach.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from public.roles
    where id = 'nurse'
      and permissions @> array['access_ot_portal', 'edit_perioperative_nursing']
  ) then
    raise exception
      'nurse role is missing perioperative nursing permissions after migration';
  end if;
end $$;
