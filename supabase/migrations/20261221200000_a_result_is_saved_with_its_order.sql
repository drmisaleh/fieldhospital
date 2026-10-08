-- A laboratory result is saved together with the order it answers, or not
-- at all.
--
-- The lab form, the quick result dialog and batch entry each made two
-- writes: the values as rows in lab_results, and the order's own copy of
-- them in actions.details. They made them in either order, and when the
-- rows failed the order was closed regardless - its values as text only,
-- so no value was flagged and no critical alert was raised, since that
-- alert fires on a new lab_results row. The order was also written whole
-- from the screen's copy, which put back any rejection or call-back logged
-- while the form was open.
--
-- record_lab_results does both in one transaction:
--   * the rows take their patient and encounter from the order, their
--     author from the session and their time from the server's clock;
--   * only the result keys of the order change; its specimen, call-back and
--     review stamps are left as they are;
--   * the order closes when every ordered test has a final value, which the
--     server works out, not the screen;
--   * a rejected, cancelled, withdrawn or held order takes no result;
--   * results entered by somebody else since the screen loaded the order
--     are not overwritten: it is refused, and the screen says so;
--   * a retry with the same request id returns the first answer instead of
--     filing the values twice (the request ledger is the pharmacy's by
--     name, 20261220200001; it keeps any write that must happen once).

create or replace function public.record_lab_results(
  p_action_id  uuid,
  p_results    jsonb,
  p_order      jsonb,
  p_based_on   jsonb default null,
  p_request_id uuid  default null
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
  v_tests       jsonb;
  v_test        text;
  v_ready       boolean := true;
  v_now         timestamptz := now();
  v_name        text;
  v_status      text;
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

  insert into public.lab_results (
    action_id, patient_id, encounter_id, component_id, component_code, component_name,
    unit, numeric_value, text_value, ref_range_low, ref_range_high, ref_range_text,
    flag, technician_notes, status, reported_by, reported_at
  )
  select v_action.id, v_action.patient_id, v_action.encounter_id,
         r.component_id, r.component_code, r.component_name,
         r.unit, r.numeric_value, r.text_value, r.ref_range_low, r.ref_range_high, r.ref_range_text,
         coalesce(r.flag, 'normal'), nullif(trim(coalesce(r.technician_notes, '')), ''),
         case when r.status = 'preliminary' then 'preliminary' else 'final' end,
         auth.uid(), v_now
    from jsonb_to_recordset(coalesce(p_results, '[]'::jsonb)) as r(
           component_id uuid, component_code text, component_name text, unit text,
           numeric_value numeric, text_value text, ref_range_low numeric, ref_range_high numeric,
           ref_range_text text, flag public.lab_result_flag, technician_notes text, status text);

  select name into v_name from public.profiles where id = auth.uid();

  v_details := (v_details - 'resultDraft' - 'preliminaryTests' - 'incompleteTests')
    || jsonb_build_object(
         'testResults',        v_values,
         'result',             p_order -> 'result',
         'technicianNotes',    p_order -> 'technicianNotes',
         'attachments',        coalesce(p_order -> 'attachments', v_details -> 'attachments', '[]'::jsonb),
         'resultsEnteredAt',   v_now,
         'resultsEnteredBy',   coalesce(v_name, 'Staff'),
         'resultsEnteredById', auth.uid()
       )
    || case when jsonb_array_length(v_preliminary) > 0
            then jsonb_build_object('preliminaryTests', v_preliminary) else '{}'::jsonb end
    || case when jsonb_array_length(v_incomplete) > 0
            then jsonb_build_object('incompleteTests', v_incomplete) else '{}'::jsonb end
    || case when v_ready
            then jsonb_build_object('completedAt', v_now,
                                    'completedBy', coalesce(v_name, 'Staff'),
                                    'completedById', auth.uid())
            else '{}'::jsonb end;

  update public.actions
     set details    = v_details,
         status     = case when v_ready then 'completed' else status end,
         updated_at = v_now
   where id = v_action.id;

  perform public._pharmacy_request_done(p_request_id, v_action.id);

  return jsonb_build_object(
    'completed', v_ready or lower(v_action.status) = 'completed'
  );
end;
$$;

revoke execute on function public.record_lab_results(uuid, jsonb, jsonb, jsonb, uuid) from public, anon;
grant execute on function public.record_lab_results(uuid, jsonb, jsonb, jsonb, uuid) to authenticated, service_role;

comment on function public.record_lab_results(uuid, jsonb, jsonb, jsonb, uuid) is
  'Files laboratory results and the order''s record of them in one transaction; closes the order when every test has a final value.';
