-- A request is not completed with nothing run.
--
-- "Mark Unset as N/A" set every test with no value to N/A, and N/A counts as
-- a result, so one tap closed an order with no values and no reason. The
-- form now asks why a test is not run and keeps the reason in the
-- laboratory's note; and record_lab_results refuses to complete an order
-- whose every test is N/A - that is a request to cancel, with its reason
-- (cancel_order), not a result.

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
    -- A result is from a specimen the laboratory has: one never recorded
    -- as drawn or received has nothing to have been tested.
    when 'requested' then
      raise exception 'This specimen has not been recorded as drawn or received. Mark it received first.'
        using errcode = 'P0001', hint = 'not_received';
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
  -- "N/A" is the bench's word for a test it will not run. An order where
  -- every test is N/A was run for nothing: it is cancelled, with its
  -- reason, not completed with no result (20261221200009).
  if v_ready and not exists (
    select 1 from jsonb_array_elements_text(v_tests) t
     where upper(trim(coalesce(v_values ->> t, ''))) not in ('N/A', 'NA')
  ) then
    raise exception 'Nothing on this request was run. Cancel it instead, with the reason.'
      using errcode = 'P0001', hint = 'nothing_run';
  end if;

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

  -- Whether the order's latest values hold a critical one: what the
  -- worklist's Critical chip and its call-back reminder read
  -- (20261221200005). A correction that clears the value clears it.
  update public.actions
     set details    = v_details || jsonb_build_object(
                        'criticalResult', public.lab_result_is_critical(v_action.id)),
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
