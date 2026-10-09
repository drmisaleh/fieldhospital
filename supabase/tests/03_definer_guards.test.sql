-- A definer function the app calls asks for its callers' permission
-- (20261225200000).
begin;
select plan(7);

select tests.create_role('test_nobody', '{}');
create temp table who as select tests.create_user('doctor') as doctor, tests.create_user('test_nobody') as nobody;
grant select on who to authenticated;

select tests.act_as((select nobody from who));
select throws_ok($$ select public.release_orders_on_arrival(gen_random_uuid()) $$, '42501', null,
  'checking a patient in needs edit_encounter or create_encounter');
select throws_ok($$ select public.cancel_orders_held_for_arrival(gen_random_uuid(), 'x') $$, '42501', null,
  'cancelling a visit''s held orders needs edit_encounter');
select throws_ok($$ select public.expire_blood_units() $$, '42501', null,
  'the expiry sweep is run from the blood bank');
select throws_ok($$ select public.transfusion_start_refusal_reason(gen_random_uuid(), gen_random_uuid()) $$, '42501', null,
  'checking a unit for transfusion needs a blood permission');
select tests.as_owner();

select tests.act_as((select doctor from who));
select lives_ok($$ select public.release_orders_on_arrival(gen_random_uuid()) $$, 'a doctor may');
select is(public.transfusion_start_refusal_reason(gen_random_uuid(), gen_random_uuid()),
  'That unit is not in the registry.', 'and is answered');
select throws_ok($$ select public.post_theatre_fluid_balance(gen_random_uuid(), false) $$, '42501', null,
  'the theatre fluid posting is the database''s own');
select tests.as_owner();

select * from finish();
rollback;
