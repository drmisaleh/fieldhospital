-- A released laboratory result is kept as it was released; a correction is
-- a new result that says what it replaces and why; a critical result or a
-- correction is checked by a second person.
--
--   1. lab_results was writable by anyone who could enter results, or
--      configure the facility: a released value could be edited or deleted
--      in place with no trace, filed on another patient, and every active
--      user could read every result. Results are now written only by the
--      functions that file them (record_lab_results, record_outside_lab_
--      results), never edited and never deleted. The one change allowed is
--      the patient, when an unidentified casualty is merged into a record
--      (merge_mci_patient), and the second check below.
--   2. Reading a result needs what reading the order needs: the chart, or
--      the laboratory's own permissions (as actions_select, 20261025100000).
--   3. Deleting an order, an encounter or a patient no longer takes its
--      results with it: the foreign keys restrict, and a laboratory order
--      with results says to correct instead.
--   4. A value is flagged when it is filed, not again on any later change
--      to the row against whatever the catalog says by then.
--   5. Changing a value on a completed order is a correction: it needs a
--      reason, files the new value as superseding the old, is kept in the
--      order's history, reopens the clinician's review (completedAt moves)
--      and tells the orderer and whoever reviewed it. A value re-sent
--      unchanged is not filed again.
--   6. The second check (the hospital chose "release, then check"): a
--      critical value or a correction is on the chart at once, so the ward
--      is not kept waiting, and is marked as awaiting a second check until
--      somebody in the laboratory other than whoever entered it confirms it
--      (check_lab_results). The order carries secondCheckDue while any of
--      its results wait, for the worklist to find.

-- 1-3. Columns, keys and access ---------------------------------------------

alter table public.lab_results
  add column if not exists supersedes_id      uuid references public.lab_results (id) on delete restrict,
  add column if not exists correction_reason  text,
  add column if not exists check_due          boolean not null default false,
  add column if not exists checked_at         timestamptz,
  add column if not exists checked_by         uuid references public.profiles (id),
  add column if not exists checked_by_name    text;

create index if not exists lab_results_check_due_idx
  on public.lab_results (action_id) where check_due and checked_at is null;
create index if not exists lab_results_supersedes_idx
  on public.lab_results (supersedes_id) where supersedes_id is not null;

alter table public.lab_results
  drop constraint lab_results_action_id_fkey,
  add constraint lab_results_action_id_fkey
    foreign key (action_id) references public.actions (id) on delete restrict,
  drop constraint lab_results_encounter_id_fkey,
  add constraint lab_results_encounter_id_fkey
    foreign key (encounter_id) references public.encounters (id) on delete restrict,
  drop constraint lab_results_patient_id_fkey,
  add constraint lab_results_patient_id_fkey
    foreign key (patient_id) references public.patients (id) on delete restrict;

drop policy if exists lab_results_write on public.lab_results;
drop policy if exists lab_results_read on public.lab_results;
create policy lab_results_read on public.lab_results
  for select using (
    public.is_active_user() and (
      (select public.has_permission('view_patient_chart'))
      or (select public.has_permission('access_lab_portal'))
      or (select public.has_permission('enter_lab_results'))
      or (select public.has_permission('collect_specimen'))
    )
  );

revoke insert, update, delete, truncate, references, trigger on public.lab_results from anon, authenticated;
revoke all on public.lab_results from anon;

-- A laboratory order with results is corrected, not deleted.
create or replace function public.keep_resulted_lab_order()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if old.category = 'laboratory'
     and exists (select 1 from public.lab_results r where r.action_id = old.id) then
    raise exception 'This request has results, so it is kept. Correct a wrong value instead.'
      using errcode = '42501';
  end if;
  return old;
end;
$$;

drop trigger if exists actions_keep_resulted_lab_order on public.actions;
create trigger actions_keep_resulted_lab_order
  before delete on public.actions
  for each row execute function public.keep_resulted_lab_order();

-- 4. Flagged once ------------------------------------------------------------

drop trigger if exists trg_eval_lab_flag on public.lab_results;
create trigger trg_eval_lab_flag
  before insert on public.lab_results
  for each row execute function public.evaluate_lab_flag();

-- 6. Which results wait for a second check. Named to run after
-- trg_eval_lab_flag (triggers fire in name order), so it sees the flag the
-- server gave.
create or replace function public.lab_result_second_check()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.check_due := not coalesce(new.is_external, false) and (
    new.flag in ('critical_low', 'critical_high')
    or nullif(trim(coalesce(new.correction_reason, '')), '') is not null
  );
  new.checked_at := null;
  new.checked_by := null;
  new.checked_by_name := null;
  return new;
end;
$$;

drop trigger if exists trg_second_check on public.lab_results;
create trigger trg_second_check
  before insert on public.lab_results
  for each row execute function public.lab_result_second_check();

-- 1. Kept as released ----------------------------------------------------------

create or replace function public.lab_results_kept()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_changed text[];
begin
  if tg_op = 'DELETE' then
    raise exception 'A laboratory result is kept as it was released; file a correction instead.'
      using errcode = '42501';
  end if;
  select coalesce(array_agg(n.key), '{}') into v_changed
    from jsonb_each(to_jsonb(new)) n
    join jsonb_each(to_jsonb(old)) o using (key)
   where n.value is distinct from o.value;

  -- A casualty merged into their record takes their results along.
  if v_changed <@ array['patient_id'] then
    return new;
  end if;
  -- The second check, once, through check_lab_results.
  if v_changed <@ array['checked_at', 'checked_by', 'checked_by_name']
     and old.checked_at is null
     and current_setting('app.lab_second_check', true) = 'on' then
    return new;
  end if;
  raise exception 'A laboratory result is kept as it was released; file a correction instead.'
    using errcode = '42501';
end;
$$;

drop trigger if exists lab_results_kept on public.lab_results;
create trigger lab_results_kept
  before update or delete on public.lab_results
  for each row execute function public.lab_results_kept();

-- 5-6. Filing results, now with corrections ------------------------------------

drop function if exists public.record_lab_results(uuid, jsonb, jsonb, jsonb, uuid);

create or replace function public.record_lab_results(
  p_action_id         uuid,
  p_results           jsonb,
  p_order             jsonb,
  p_based_on          jsonb default null,
  p_request_id        uuid  default null,
  p_correction_reason text  default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action      public.actions;
  v_details     jsonb;
  v_prior       jsonb;
  v_values      jsonb := coalesce(p_order -> 'testResults', '{}'::jsonb);
  v_preliminary jsonb := coalesce(p_order -> 'preliminaryTests', '[]'::jsonb);
  v_incomplete  jsonb := coalesce(p_order -> 'incompleteTests', '[]'::jsonb);
  v_reason      text  := nullif(trim(coalesce(p_correction_reason, '')), '');
  v_tests       jsonb;
  v_test        text;
  v_ready       boolean := true;
  v_released    boolean;
  v_correcting  boolean;
  v_check_due   boolean;
  v_now         timestamptz := now();
  v_name        text;
  v_status      text;
  v_patient     text;
begin
  if not public.has_permission('enter_lab_results') then
    raise exception 'You do not have permission to enter laboratory results.'
      using errcode = '42501';
  end if;
  if jsonb_typeof(coalesce(p_results, '[]'::jsonb)) <> 'array'
     or jsonb_typeof(v_values) <> 'object'
     or jsonb_typeof(v_preliminary) <> 'array'
     or jsonb_typeof(v_incomplete) <> 'array' then
    raise exception 'The results are not in the expected form.' using errcode = '22023';
  end if;

  -- Asked again after a lost answer: say what the first call did.
  v_prior := public._pharmacy_request(p_request_id, 'lab_results');
  if v_prior is not null then
    select status into v_status from public.actions where id = p_action_id;
    return jsonb_build_object('completed', lower(coalesce(v_status, '')) = 'completed');
  end if;

  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That request no longer exists.' using errcode = 'P0002';
  end if;
  if v_action.category <> 'laboratory' then
    raise exception 'Only a laboratory request takes laboratory results.' using errcode = '22023';
  end if;
  case lower(v_action.status)
    when 'rejected' then
      raise exception 'The specimen was rejected; it must be redrawn before results are entered.'
        using errcode = 'P0001', hint = 'rejected';
    when 'cancelled' then
      raise exception 'This request was cancelled, so it takes no results.'
        using errcode = 'P0001', hint = 'cancelled';
    when 'discontinued' then
      if coalesce(v_action.details ->> 'completedAt', '') = '' then
        raise exception 'This request was stopped, so it takes no results.'
          using errcode = 'P0001', hint = 'cancelled';
      end if;
    when 'held' then
      raise exception 'This request is on hold; it takes results once it is released.'
        using errcode = 'P0001', hint = 'held';
    else
      null;
  end case;

  v_details := coalesce(v_action.details, '{}'::jsonb);

  -- The values the screen started from. Different now means somebody else
  -- entered or changed a result meanwhile; saving over it would lose theirs.
  if p_based_on is not null
     and coalesce(v_details -> 'testResults', '{}'::jsonb) is distinct from p_based_on then
    raise exception 'Somebody else has entered results on this request since you opened it. Open it again to see theirs.'
      using errcode = 'P0001', hint = 'stale';
  end if;

  -- A completed order's values are released: changing one is a correction,
  -- and a correction says why.
  v_released := lower(v_action.status) = 'completed'
                or coalesce(v_details ->> 'completedAt', '') <> '';
  v_correcting := v_released
                  and coalesce(v_details -> 'testResults', '{}'::jsonb) is distinct from v_values;
  if v_correcting and v_reason is null then
    raise exception 'A released result is corrected with a reason.'
      using errcode = 'P0001', hint = 'reason_required';
  end if;

  -- Closed once every ordered test has a final value: one with no value, a
  -- panel begun and unfinished, or a preliminary value keeps it open.
  v_tests := coalesce(v_details -> 'tests', '[]'::jsonb);
  if jsonb_typeof(v_tests) <> 'array' or jsonb_array_length(v_tests) = 0 then
    v_ready := false;
  else
    for v_test in select jsonb_array_elements_text(v_tests) loop
      if trim(coalesce(v_values ->> v_test, '')) = ''
         or v_incomplete ? v_test
         or v_preliminary ? v_test then
        v_ready := false;
        exit;
      end if;
    end loop;
  end if;

  -- Each value beside the one it replaces. A value sent again unchanged is
  -- already filed and is not filed twice.
  insert into public.lab_results (
    action_id, patient_id, encounter_id, component_id, component_code, component_name,
    unit, numeric_value, text_value, ref_range_low, ref_range_high, ref_range_text,
    flag, technician_notes, status, reported_by, reported_at,
    supersedes_id, correction_reason
  )
  select v_action.id, v_action.patient_id, v_action.encounter_id,
         r.component_id, r.component_code, r.component_name,
         r.unit, r.numeric_value, r.text_value, r.ref_range_low, r.ref_range_high, r.ref_range_text,
         coalesce(r.flag, 'normal'), nullif(trim(coalesce(r.technician_notes, '')), ''),
         r.status_, auth.uid(), v_now,
         prev.id,
         case when v_released and prev.id is not null then v_reason end
    from (
      select x.*, case when x.status = 'preliminary' then 'preliminary' else 'final' end as status_
        from jsonb_to_recordset(coalesce(p_results, '[]'::jsonb)) as x(
               component_id uuid, component_code text, component_name text, unit text,
               numeric_value numeric, text_value text, ref_range_low numeric, ref_range_high numeric,
               ref_range_text text, flag public.lab_result_flag, technician_notes text, status text)
    ) r
    left join lateral (
      select l.id, l.text_value, l.status, l.unit
        from public.lab_results l
       where l.action_id = v_action.id and l.component_code = r.component_code
       order by l.reported_at desc, l.created_at desc
       limit 1
    ) prev on true
   where prev.id is null
      or prev.text_value is distinct from r.text_value
      or prev.status is distinct from r.status_
      or coalesce(prev.unit, '') is distinct from coalesce(r.unit, '');

  v_check_due := exists (
    select 1 from public.lab_results l
     where l.action_id = v_action.id and l.check_due and l.checked_at is null
  );

  select name into v_name from public.profiles where id = auth.uid();

  v_details := (v_details - 'resultDraft' - 'preliminaryTests' - 'incompleteTests')
    || jsonb_build_object(
         'testResults',        v_values,
         'result',             p_order -> 'result',
         'technicianNotes',    p_order -> 'technicianNotes',
         'attachments',        coalesce(p_order -> 'attachments', v_details -> 'attachments', '[]'::jsonb),
         'resultsEnteredAt',   v_now,
         'resultsEnteredBy',   coalesce(v_name, 'Staff'),
         'resultsEnteredById', auth.uid(),
         'secondCheckDue',     v_check_due
       )
    || case when jsonb_array_length(v_preliminary) > 0
            then jsonb_build_object('preliminaryTests', v_preliminary) else '{}'::jsonb end
    || case when jsonb_array_length(v_incomplete) > 0
            then jsonb_build_object('incompleteTests', v_incomplete) else '{}'::jsonb end
    || case when v_ready
            then jsonb_build_object('completedAt', v_now,
                                    'completedBy', coalesce(v_name, 'Staff'),
                                    'completedById', auth.uid())
            else '{}'::jsonb end
    || case when v_correcting
            then jsonb_build_object(
                   'correctedAt', v_now,
                   'correctedBy', coalesce(v_name, 'Staff'),
                   'correctedById', auth.uid(),
                   'correctionReason', v_reason,
                   'corrections', coalesce(v_details -> 'corrections', '[]'::jsonb)
                     || jsonb_build_array(jsonb_build_object(
                          'at', v_now,
                          'by', coalesce(v_name, 'Staff'),
                          'byId', auth.uid(),
                          'reason', v_reason,
                          'before', coalesce(v_details -> 'testResults', '{}'::jsonb),
                          'after', v_values
                        )))
            else '{}'::jsonb end;

  update public.actions
     set details    = v_details,
         status     = case when v_ready then 'completed' else status end,
         updated_at = v_now
   where id = v_action.id;

  -- The orderer, and whoever already signed the old value off, hear that it
  -- changed.
  if v_correcting then
    select name into v_patient from public.patients where id = v_action.patient_id;
    perform public.notify_users(
      p_recipients    => (
        select coalesce(array_agg(distinct x), '{}'::uuid[])
          from unnest(array[
                 public.try_uuid(v_action.requested_by_id),
                 public.try_uuid(v_action.details ->> 'resultReviewedById')
               ]) as x
         where x is not null
      ),
      p_category      => 'lab_corrected',
      p_severity      => 'warning',
      p_title         => 'Corrected result: ' || coalesce(v_patient, 'a patient') || ' - ' || v_action.title,
      p_body          => v_reason,
      p_dedupe_suffix => v_action.id::text || ':' || extract(epoch from v_now)::text,
      p_patient_id    => v_action.patient_id,
      p_encounter_id  => v_action.encounter_id,
      p_source_table  => 'actions',
      p_source_id     => v_action.id,
      p_action_route  => '/encounters/' || v_action.encounter_id::text || '/orders'
    );
  end if;

  perform public._pharmacy_request_done(p_request_id, v_action.id);

  return jsonb_build_object(
    'completed', v_ready or v_released
  );
end;
$$;

revoke execute on function public.record_lab_results(uuid, jsonb, jsonb, jsonb, uuid, text) from public, anon;
grant execute on function public.record_lab_results(uuid, jsonb, jsonb, jsonb, uuid, text) to authenticated, service_role;

-- 6. The second check ----------------------------------------------------------

create or replace function public.check_lab_results(p_action_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action  public.actions;
  v_name    text;
  v_count   integer;
begin
  if not public.has_permission('enter_lab_results') then
    raise exception 'A second check is the laboratory''s to make.' using errcode = '42501';
  end if;

  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That request no longer exists.' using errcode = 'P0002';
  end if;
  if not exists (
    select 1 from public.lab_results
     where action_id = v_action.id and check_due and checked_at is null
  ) then
    raise exception 'Nothing on this request is waiting for a second check.'
      using errcode = 'P0001', hint = 'nothing_due';
  end if;
  if exists (
    select 1 from public.lab_results
     where action_id = v_action.id and check_due and checked_at is null
       and reported_by = auth.uid()
  ) then
    raise exception 'A second check is made by somebody other than whoever entered the result.'
      using errcode = '42501', hint = 'own_result';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  perform set_config('app.lab_second_check', 'on', true);
  update public.lab_results
     set checked_at = now(),
         checked_by = auth.uid(),
         checked_by_name = coalesce(v_name, 'Staff')
   where action_id = v_action.id and check_due and checked_at is null;
  get diagnostics v_count = row_count;
  perform set_config('app.lab_second_check', '', true);

  update public.actions
     set details = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'secondCheckDue', false,
           'secondCheckedAt', now(),
           'secondCheckedBy', coalesce(v_name, 'Staff'),
           'secondCheckedById', auth.uid()
         ),
         updated_at = now()
   where id = v_action.id;

  return v_count;
end;
$$;

revoke execute on function public.check_lab_results(uuid) from public, anon;
grant execute on function public.check_lab_results(uuid) to authenticated, service_role;

comment on function public.check_lab_results(uuid) is
  'The second check of a laboratory order''s critical or corrected results, by somebody other than whoever entered them.';
