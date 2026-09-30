-- Migration: 20261018100000_the_test_catalog_has_its_own_permission.sql
-- Description: Maintaining the laboratory test catalog is its own permission.
--
-- lab_tests and lab_test_components have been written under
-- configure_facility since 20260918000000, the same permission that manages
-- wards, beds, clinics and theatres. That put the catalog in the wrong hands
-- twice over: a facility administrator could rewrite a reference range
-- without anyone in the laboratory being asked, and the laboratory could not
-- maintain its own vocabulary without being handed the keys to the building.
--
--   - manage_lab_catalog is new. It gates every write to lab_tests and
--     lab_test_components; reads stay open to any active user, because a
--     clinician ordering a test needs to see what is orderable.
--   - configure_facility no longer reaches the catalog. admin holds it
--     explicitly (the bypass went in 20260922900000), so nothing an
--     administrator could do yesterday is lost.
--   - labTech is granted it. In a field hospital the technician is the
--     laboratory, and the catalog is theirs to keep. A facility that wants
--     a narrower bench can take it off the role; labTech is not a system
--     role everywhere, so the grant is a no-op where it has been renamed.
--   - enter_lab_results is deliberately not implied and does not imply it:
--     entering a value is routine bench work, changing the range every
--     value is flagged against is not.

-- ---------------------------------------------------------------------------
-- 1. Permission
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['manage_lab_catalog']) as code
),
updated_at = now()
where id in ('admin', 'labTech');

-- ---------------------------------------------------------------------------
-- 2. Policies
-- ---------------------------------------------------------------------------
drop policy if exists lab_tests_admin on public.lab_tests;
create policy lab_tests_admin on public.lab_tests
  for all using (public.has_permission('manage_lab_catalog'))
  with check (public.has_permission('manage_lab_catalog'));

drop policy if exists lab_components_admin on public.lab_test_components;
create policy lab_components_admin on public.lab_test_components
  for all using (public.has_permission('manage_lab_catalog'))
  with check (public.has_permission('manage_lab_catalog'));

comment on policy lab_tests_admin on public.lab_tests is
  'Writing the catalog needs manage_lab_catalog, not configure_facility: '
  'the tests and their ranges are the laboratory''s to keep.';

-- ---------------------------------------------------------------------------
-- 3. Assertion
--
-- Fail rather than deploy a catalog nobody can edit.
-- ---------------------------------------------------------------------------
do $$
begin
  if not exists (
    select 1 from public.roles
     where id = 'admin' and permissions @> array['manage_lab_catalog']
  ) then
    raise exception 'admin does not hold manage_lab_catalog; the catalog would be read-only for everyone.';
  end if;
end $$;
