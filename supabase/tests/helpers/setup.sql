-- Helpers for the database tests (supabase/tests/*.test.sql).
--
-- Loaded by tool/db_tests.sh into the throwaway database the tests run in,
-- never into the hospital's. Each test builds the users, patients and visits
-- it needs inside its own transaction and rolls them back.

create extension if not exists pgtap with schema extensions;
create schema if not exists tests;
grant usage on schema tests to anon, authenticated;

-- A signed-in user holding [p_role]'s permissions.
create or replace function tests.create_user(p_role text, p_name text default null)
returns uuid
language plpgsql
as $$
declare
  v_id uuid := gen_random_uuid();
begin
  insert into auth.users (id, email) values (v_id, v_id || '@tests.local');
  alter table public.profiles disable trigger user;
  insert into public.profiles (id, name, email, role, is_active)
  values (v_id, coalesce(p_name, 'Test ' || p_role), v_id || '@tests.local', p_role, true)
  on conflict (id) do update set role = excluded.role, name = excluded.name, is_active = true;
  alter table public.profiles enable trigger user;
  return v_id;
end;
$$;

-- A role holding exactly [p_permissions], for a test that needs one.
create or replace function tests.create_role(p_id text, p_permissions text[])
returns text
language sql
as $$
  insert into public.roles (id, name, permissions)
  values (p_id, p_id, p_permissions)
  on conflict (id) do update set permissions = excluded.permissions
  returning id;
$$;

-- Act as [p_user] for the rest of the transaction, through row-level
-- security, as the API would.
create or replace function tests.act_as(p_user uuid)
returns void
language plpgsql
as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', p_user::text, true);
  execute 'set local role authenticated';
end;
$$;

create or replace function tests.act_as_anon()
returns void
language plpgsql
as $$
begin
  perform set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  perform set_config('request.jwt.claim.sub', '', true);
  execute 'set local role anon';
end;
$$;

-- Back to the database owner, past row-level security, to arrange or check.
create or replace function tests.as_owner()
returns void
language plpgsql
as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.jwt.claim.sub', '', true);
end;
$$;

create or replace function tests.create_patient(p_gender text default 'female', p_dob date default date '1990-01-01')
returns uuid
language sql
as $$
  insert into public.patients (name, date_of_birth, gender, national_id)
  values ('Test Patient ' || substr(gen_random_uuid()::text, 1, 6), p_dob,
          p_gender::public.gender, 'TEST-' || gen_random_uuid())
  returning id;
$$;

create or replace function tests.create_encounter(p_patient uuid, p_type text default 'er')
returns uuid
language sql
as $$
  insert into public.encounters (patient_id, type, "timestamp", modules)
  values (p_patient, p_type::public.service_type, now(), '{}')
  returning id;
$$;

create or replace function tests.create_plan(p_encounter uuid)
returns uuid
language sql
as $$
  insert into public.plans (patient_id, encounter_id, title, plan_type)
  select patient_id, id, 'Test plan', 'custom' from public.encounters where id = p_encounter
  returning id;
$$;

-- An active medication order on [p_encounter], as the owner.
create or replace function tests.create_med_order(
  p_encounter uuid, p_name text default 'Metronidazole', p_route text default 'IV',
  p_schedule jsonb default '{"kind": "fixedInterval", "intervalHours": 8}')
returns uuid
language sql
as $$
  insert into public.medication_orders
    (patient_id, encounter_id, plan_id, medication_id, medication_name, dose, unit, route,
     schedule, course, start_at, status)
  select e.patient_id, e.id, tests.create_plan(e.id), p_name, p_name, '500', 'mg', p_route,
         p_schedule, '{}'::jsonb, now(), 'active'
    from public.encounters e where e.id = p_encounter
  returning id;
$$;

-- Discharge [p_encounter] as its last step does, with [p_follow_up] when it
-- ends in an admission (execute_encounter_discharge needs a disposition
-- order; the trigger under test fires on the same update).
create or replace function tests.discharge(p_encounter uuid, p_disposition text, p_follow_up uuid default null)
returns void
language plpgsql
as $$
begin
  perform set_config('app.discharge_order_encounter', p_encounter::text, true);
  update public.encounters
     set discharge_date_time = clock_timestamp(),
         disposition = p_disposition::public.encounter_disposition,
         follow_up_encounter_id = p_follow_up
   where id = p_encounter;
  perform set_config('app.discharge_order_encounter', '', true);
end;
$$;

grant execute on all functions in schema tests to anon, authenticated;
