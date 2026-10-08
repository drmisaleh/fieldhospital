-- A laboratory order's specimen, result, call-back and check stamps are
-- written by the functions that record them, never straight from the app.
--
-- actions_update lets anyone who may enter results, or place orders, update
-- a laboratory order, and keep_order_details guarded none of these keys.
-- So collectedAt, receivedAt, a rejection, the run, the critical call-back,
-- the values and the completion could all be set or erased by a plain
-- update, and advance_lab_specimen, reject_lab_specimen, start_lab_run,
-- record_lab_critical_callback and record_lab_results were optional. The
-- form's draft save writes the whole order from its copy of it, which put
-- back whatever had changed since the form was opened: a rejection or a
-- call-back logged meanwhile was erased.
--
-- guard_lab_order, on a write straight from the app (a function runs as its
-- owner, not as the API's role):
--   * keeps every key in lab_order_server_keys() as the database has it;
--   * keeps the status: a laboratory order moves on through its specimen,
--     its results or its cancellation, each a function. Completing it
--     directly - the ER STAT panel's "Complete", with no result - is
--     refused rather than ignored;
--   * keeps who ordered it, and on a new order sets it to whoever is
--     placing it: critical alerts go to that person, and a laboratory
--     user could name anybody;
--   * files a new order with none of those keys, and not as completed.

create or replace function public.lab_order_server_keys()
returns text[]
language sql
immutable
as $$
  select array[
    -- The specimen (advance_lab_specimen, reject_lab_specimen, start_lab_run).
    'collectedAt', 'collectedBy', 'collectedById', 'collectedNotes',
    'sentAt', 'sentBy', 'sentById', 'sentNotes',
    'receivedAt', 'receivedBy', 'receivedById', 'receivedNotes',
    'redrawnAt',
    'rejectedAt', 'rejectedBy', 'rejectedById', 'rejectionReason', 'rejectionNotes',
    'rejectionHistory',
    'processingStartedAt', 'processingStartedBy', 'processingStartedById',
    -- The critical call-back (record_lab_critical_callback).
    'criticalCallbackTo', 'criticalCallbackAt', 'criticalCallbackBy', 'criticalCallbackById',
    'criticalCallbackReadBack', 'criticalCallbackNotes',
    -- The results (record_lab_results, record_outside_lab_results).
    'testResults', 'result', 'technicianNotes', 'preliminaryTests', 'incompleteTests',
    'completedAt', 'completedBy', 'completedById',
    'resultsEnteredAt', 'resultsEnteredBy', 'resultsEnteredById',
    'isExternal', 'externalFacility', 'externalCollectedAt',
    -- Corrections and the second check (20261221200001).
    'correctedAt', 'correctedBy', 'correctedById', 'correctionReason', 'corrections',
    'secondCheckDue', 'secondCheckedAt', 'secondCheckedBy', 'secondCheckedById'
  ]
$$;

create or replace function public.guard_lab_order()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_keys text[] := public.lab_order_server_keys();
  v_kept jsonb;
begin
  if new.category <> 'laboratory'
     and (tg_op = 'INSERT' or old.category <> 'laboratory') then
    return new;
  end if;
  -- A function writes as its owner; only a write straight from the app is
  -- held to this.
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;

  if tg_op = 'INSERT' then
    if lower(coalesce(new.status, '')) in ('completed', 'reported') then
      raise exception 'A laboratory order is completed by its results, entered in the laboratory.'
        using errcode = '42501';
    end if;
    new.details := coalesce(new.details, '{}'::jsonb) - v_keys;
    new.requested_by_id := coalesce(auth.uid()::text, new.requested_by_id);
    return new;
  end if;

  if old.category is distinct from new.category then
    raise exception 'A laboratory order stays a laboratory order; place a new one.'
      using errcode = '42501';
  end if;

  if new.status is distinct from old.status then
    if lower(coalesce(new.status, '')) in ('completed', 'reported') then
      raise exception 'A laboratory order is completed by its results, entered in the laboratory.'
        using errcode = '42501';
    end if;
    -- A copy of the order loaded before its specimen moved on; what the
    -- database has stands.
    new.status := old.status;
  end if;

  select coalesce(jsonb_object_agg(k, old.details -> k), '{}'::jsonb)
    into v_kept
    from unnest(v_keys) as k
   where coalesce(old.details, '{}'::jsonb) ? k;
  new.details := (coalesce(new.details, '{}'::jsonb) - v_keys) || v_kept;
  new.requested_by_id := old.requested_by_id;
  return new;
end;
$$;

drop trigger if exists actions_guard_lab_order on public.actions;
create trigger actions_guard_lab_order
  before insert or update on public.actions
  for each row execute function public.guard_lab_order();
