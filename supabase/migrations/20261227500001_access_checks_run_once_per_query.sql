-- Access checks run once per query, not once per row.
--
-- A policy that calls has_permission(...) bare asks Postgres to run it for
-- every row the query looks at: the function is stable, but stable only
-- promises the same answer within a statement, it does not make the planner
-- cache it. Wrapped as (select has_permission(...)) it becomes an initplan,
-- run once and reused. On a table of a few hundred rows the difference is
-- invisible; on years of vitals, doses and audit events it is the difference
-- between milliseconds and seconds, and the realtime server re-runs the
-- same policies for every change it delivers.
--
-- Some policies were already written this way (20261225500000 and the chart
-- access migrations); most were not. This rewrites every policy in public
-- that calls has_permission, has_permission_strict, is_active_user, is_admin
-- or auth.uid() bare, wrapping each call and leaving everything else in the
-- expression as it was. All five take no argument or a literal, so the
-- wrapped call means exactly what the bare one did: the user and their
-- permissions do not change within a statement.
--
-- Rewritten from the stored expression, so it covers whatever policies
-- exist when it runs and is a no-op when run again (a call already inside a
-- select is left alone). supabase/tests/01_schema_invariants.test.sql
-- fails if a later migration adds a bare call.
--
-- DATABASE IMPACT
--   Policies: USING / WITH CHECK of the public policies that had a bare
--             call are re-written; who can read or write what is unchanged.
--   Tables, columns, indexes, data: none. App: none.

do $$
declare
  p record;
  -- A call to one of the five, not already preceded by "select ". Arguments
  -- are literals ('perm'::text) or none, so [^()]* is the whole argument list.
  bare constant text :=
    '(?<!select )(?<![a-z_.])((?:auth\.uid|has_permission_strict|has_permission|is_active_user|is_admin)\([^()]*\))';
  new_qual text;
  new_check text;
begin
  for p in
    select schemaname, tablename, policyname, qual, with_check
    from pg_policies
    where schemaname = 'public'
      and (qual ~* bare or with_check ~* bare)
  loop
    new_qual := regexp_replace(p.qual, bare, '(select \1)', 'gi');
    new_check := regexp_replace(p.with_check, bare, '(select \1)', 'gi');

    if p.qual is not null and p.with_check is not null then
      execute format('alter policy %I on %I.%I using (%s) with check (%s)',
        p.policyname, p.schemaname, p.tablename, new_qual, new_check);
    elsif p.qual is not null then
      execute format('alter policy %I on %I.%I using (%s)',
        p.policyname, p.schemaname, p.tablename, new_qual);
    else
      execute format('alter policy %I on %I.%I with check (%s)',
        p.policyname, p.schemaname, p.tablename, new_check);
    end if;
  end loop;
end
$$;
