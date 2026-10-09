# Database tests

pgTAP tests of what the database itself enforces: row-level security,
definer-function permissions, triggers and the RPCs the app relies on. The
Flutter tests run against `MockDatabaseService`, a second implementation of
these rules, so they cannot see a migration that breaks the real one.

```bash
tool/db_tests.sh             # every test
tool/db_tests.sh discharge   # the files whose name contains "discharge"
```

The runner restores a fresh dump of the local stack into a throwaway
database (`db_tests_<pid>`), installs pgTAP and `helpers/setup.sql` there,
runs each `*.test.sql` and drops the copy. Nothing touches the hospital's
database.

Each file is one transaction that builds what it needs and rolls back:

```sql
begin;
select plan(2);
create temp table f as select tests.create_user('doctor') as doctor,
                              tests.create_encounter(tests.create_patient()) as enc;
grant select on f to authenticated;          -- read it while acting as a user
select tests.act_as((select doctor from f)); -- through row-level security
select lives_ok($$ ... $$, 'a doctor may');
select tests.as_owner();
select * from finish();
rollback;
```

Helpers (`helpers/setup.sql`): `create_user(role)`, `create_role(id, perms)`,
`act_as(user)`, `act_as_anon()`, `as_owner()`, `create_patient()`,
`create_encounter(patient, type)`, `create_plan(encounter)`,
`create_med_order(encounter, name, route, schedule)`,
`discharge(encounter, disposition, follow_up)`.

A migration that adds a guard, a policy or a definer function adds a test
here for it.
