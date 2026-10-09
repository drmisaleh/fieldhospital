-- What holds of the whole schema: every table behind row-level security,
-- every definer function with a fixed search_path, nothing readable or
-- callable by anon beyond the four permission helpers, every view run as
-- its reader.
begin;
select plan(6);

select is(
  (select coalesce(string_agg(c.relname, ', ' order by c.relname), '')
     from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity),
  '', 'every public table has row-level security');

select is(
  (select coalesce(string_agg(p.proname, ', ' order by p.proname), '')
     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosecdef
      and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')),
  '', 'every security-definer function fixes its search_path');

select is(
  (select coalesce(string_agg(c.relname, ', ' order by c.relname), '')
     from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'v'
      and not coalesce((select bool_or(o in ('security_invoker=true', 'security_invoker=on'))
                          from unnest(c.reloptions) o), false)),
  '', 'every view runs as its reader');

select is(
  (select coalesce(string_agg(p.proname, ', ' order by p.proname), '')
     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prosecdef
      and p.prorettype <> 'trigger'::regtype
      and has_function_privilege('anon', p.oid, 'execute')
      and p.proname not in ('is_admin', 'is_active_user', 'has_permission', 'has_permission_strict')),
  '', 'anon may call no definer function but the permission helpers (20261225200000)');

select is(
  (select coalesce(string_agg(p.proname, ', ' order by p.proname), '')
     from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname in ('post_theatre_fluid_balance', 'blood_unit_provenance', 'emergency_candidates',
                        'patient_childbearing_potential', 'lab_result_is_critical',
                        'medication_order_lineage', 'blood_group_refusal_reason',
                        'encounters_reconcile_medicines', 'sweep_critical_alerts')
      and has_function_privilege('authenticated', p.oid, 'execute')),
  '', 'the database''s own functions are not callable by a user');

-- anon reads no row of any table.
create function pg_temp.anon_readable() returns text language plpgsql as $$
declare t text; n bigint; found text := '';
begin
  for t in select c.relname from pg_class c join pg_namespace s on s.oid = c.relnamespace
            where s.nspname = 'public' and c.relkind in ('r', 'v') loop
    begin
      perform tests.act_as_anon();
      execute format('select count(*) from public.%I', t) into n;
      perform tests.as_owner();
      if n > 0 then found := found || t || ' '; end if;
    exception when insufficient_privilege then
      perform tests.as_owner();
    end;
  end loop;
  return btrim(found);
end $$;
select is(pg_temp.anon_readable(), '', 'anon reads no row of any table');

select * from finish();
rollback;
