-- Migration: 20261021100000_lab_portal_enhancements.sql
-- Description: Laboratory specimen rejection & critical value call-back documentation.

-- ---------------------------------------------------------------------------
-- 1. Specimen rejection with reason and clinician alert
-- ---------------------------------------------------------------------------
create or replace function public.reject_lab_specimen(
  p_action_id uuid,
  p_reason    text,
  p_notes     text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action  public.actions;
  v_name    text;
  v_orderer uuid;
  v_now     timestamptz := now();
begin
  if nullif(trim(coalesce(p_reason, '')), '') is null then
    raise exception 'A rejection reason is required.' using errcode = '22023';
  end if;

  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That request no longer exists.' using errcode = 'P0002';
  end if;
  if v_action.category <> 'laboratory' then
    raise exception 'Only a laboratory request has a specimen.' using errcode = '22023';
  end if;

  if not (public.has_permission('enter_lab_results') or public.has_permission('collect_specimen')) then
    raise exception 'You do not have permission to reject a laboratory specimen.'
      using errcode = '42501';
  end if;

  if v_action.status in ('completed', 'reported') then
    raise exception 'That request is already completed, so its specimen cannot be rejected.'
      using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  update public.actions
     set status     = 'rejected',
         updated_at = v_now,
         details    = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'rejectedAt', v_now,
           'rejectedBy', coalesce(v_name, 'Staff'),
           'rejectedById', auth.uid(),
           'rejectionReason', trim(p_reason),
           'rejectionNotes', nullif(trim(coalesce(p_notes, '')), '')
         )
   where id = v_action.id;

  -- Notify the ordering clinician if known
  if v_action.requested_by_id is not null then
    v_orderer := public.try_uuid(v_action.requested_by_id);
    if v_orderer is not null then
      perform public.notify_users(
        p_recipients    => array[v_orderer],
        p_category      => 'lab_order',
        p_severity      => 'warning',
        p_title         => 'Lab Specimen Rejected: Redraw Needed',
        p_body          => coalesce(v_action.title, 'Laboratory Order') || ' specimen rejected (' || trim(p_reason) || '). A redraw is required.',
        p_dedupe_suffix => 'rejected:' || v_action.id::text || ':' || extract(epoch from v_now)::text,
        p_patient_id    => v_action.patient_id,
        p_encounter_id  => v_action.encounter_id,
        p_source_table  => 'actions',
        p_source_id     => v_action.id,
        p_action_route  => case when v_action.encounter_id is not null
                             then '/encounters/' || v_action.encounter_id::text
                             else null end
      );
    end if;
  end if;
end;
$$;

comment on function public.reject_lab_specimen(uuid, text, text) is
  'Rejects a laboratory specimen with a documented reason (e.g. hemolyzed, clotted, QNS) and notifies the ordering provider.';

revoke execute on function public.reject_lab_specimen(uuid, text, text) from public, anon;
grant execute on function public.reject_lab_specimen(uuid, text, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Critical value call-back documentation
-- ---------------------------------------------------------------------------
create or replace function public.record_lab_critical_callback(
  p_action_id           uuid,
  p_recipient_name      text,
  p_read_back_confirmed boolean,
  p_notes               text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action public.actions;
  v_name   text;
  v_now    timestamptz := now();
begin
  if nullif(trim(coalesce(p_recipient_name, '')), '') is null then
    raise exception 'Recipient clinician or nurse name is required.' using errcode = '22023';
  end if;

  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That request no longer exists.' using errcode = 'P0002';
  end if;
  if v_action.category <> 'laboratory' then
    raise exception 'Only a laboratory request has critical callbacks.' using errcode = '22023';
  end if;

  if not public.has_permission('enter_lab_results') then
    raise exception 'Recording a critical value callback is the laboratory''s to record.'
      using errcode = '42501';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  update public.actions
     set updated_at = v_now,
         details    = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           'criticalCallbackAt', v_now,
           'criticalCallbackBy', coalesce(v_name, 'Staff'),
           'criticalCallbackById', auth.uid(),
           'criticalCallbackTo', trim(p_recipient_name),
           'criticalCallbackReadBack', p_read_back_confirmed,
           'criticalCallbackNotes', nullif(trim(coalesce(p_notes, '')), '')
         )
   where id = v_action.id;
end;
$$;

comment on function public.record_lab_critical_callback(uuid, text, boolean, text) is
  'Records laboratory critical value telephone call-back, recipient identity, read-back confirmation, and notes.';

revoke execute on function public.record_lab_critical_callback(uuid, text, boolean, text) from public, anon;
grant execute on function public.record_lab_critical_callback(uuid, text, boolean, text) to authenticated, service_role;
