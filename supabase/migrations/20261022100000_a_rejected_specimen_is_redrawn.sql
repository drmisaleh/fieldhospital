-- Migration: 20261022100000_a_rejected_specimen_is_redrawn.sql
-- Description: A rejected specimen is drawn again, and the reason is a code.
--
-- 20261021100000 let the laboratory refuse a specimen, and told the orderer a
-- redraw was needed. It could not record the redraw: advance_lab_specimen
-- refuses any status outside its four states, so a rejected order was a dead
-- end that only a fresh order could replace.
--
--   - advance_lab_specimen accepts 'rejected' as a starting point, to
--     'collected' only: the rejection is filed under rejectionHistory, its
--     fields cleared, and the order carries on as a freshly drawn specimen.
--   - The reason is one of lab_rejection_reasons(), so rejections can be
--     counted by cause. Free text stays in the notes.
--   - A rejected order cannot be rejected again; its notification links to
--     the orders tab rather than the chart's front page.

create or replace function public.lab_rejection_reasons()
returns text[] language sql immutable as $$
  select array['hemolyzed', 'clotted', 'qns', 'wrong_container', 'unlabeled', 'damaged', 'other']
$$;

comment on function public.lab_rejection_reasons() is
  'The codes a specimen may be rejected with; LabRejectionReason in lab_worklist.dart has the words.';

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
  if p_reason is null or not (p_reason = any (public.lab_rejection_reasons())) then
    raise exception '% is not a rejection reason.', coalesce(p_reason, 'null')
      using errcode = '22023';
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
  if v_action.status = 'rejected' then
    raise exception 'That specimen is already rejected; mark it redrawn first.'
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
           'rejectionReason', p_reason,
           'rejectionNotes', nullif(trim(coalesce(p_notes, '')), '')
         )
   where id = v_action.id;

  if v_action.requested_by_id is not null then
    v_orderer := public.try_uuid(v_action.requested_by_id);
    if v_orderer is not null then
      perform public.notify_users(
        p_recipients    => array[v_orderer],
        p_category      => 'lab_order',
        p_severity      => 'warning',
        p_title         => 'Lab Specimen Rejected: Redraw Needed',
        p_body          => coalesce(v_action.title, 'Laboratory Order') || ' specimen rejected (' || replace(p_reason, '_', ' ') || '). A redraw is required.',
        p_dedupe_suffix => 'rejected:' || v_action.id::text || ':' || extract(epoch from v_now)::text,
        p_patient_id    => v_action.patient_id,
        p_encounter_id  => v_action.encounter_id,
        p_source_table  => 'actions',
        p_source_id     => v_action.id,
        p_action_route  => case when v_action.encounter_id is not null
                             then '/encounters/' || v_action.encounter_id::text || '/orders'
                             else null end
      );
    end if;
  end if;
end;
$$;

comment on function public.reject_lab_specimen(uuid, text, text) is
  'Rejects a laboratory specimen with a coded reason (lab_rejection_reasons) and notifies the orderer that a redraw is needed.';

revoke execute on function public.reject_lab_specimen(uuid, text, text) from public, anon;
grant execute on function public.reject_lab_specimen(uuid, text, text) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- The redraw
-- ---------------------------------------------------------------------------
create or replace function public.advance_lab_specimen(
  p_action_id uuid,
  p_to_state  text,
  p_notes     text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_action   public.actions;
  v_from     int;
  v_to       int;
  v_states   text[] := public.lab_specimen_states();
  v_name     text;
  v_now      timestamptz := now();
  v_details  jsonb;
  v_redraw   boolean := false;
begin
  if p_to_state is null or not (p_to_state = any (v_states)) then
    raise exception '% is not a specimen state.', coalesce(p_to_state, 'null')
      using errcode = '22023';
  end if;

  select * into v_action from public.actions where id = p_action_id for update;
  if not found then
    raise exception 'That request no longer exists.' using errcode = 'P0002';
  end if;
  if v_action.category <> 'laboratory' then
    raise exception 'Only a laboratory request has a specimen.' using errcode = '22023';
  end if;

  -- The laboratory receives; the ward draws and sends. Whoever may enter
  -- results may do any of it, because they are already trusted with the
  -- result itself.
  if p_to_state = 'received' then
    if not public.has_permission('enter_lab_results') then
      raise exception 'Receiving a specimen is the laboratory''s to record.'
        using errcode = '42501';
    end if;
  elsif not (public.has_permission('collect_specimen')
             or public.has_permission('enter_lab_results')) then
    raise exception 'You do not have permission to record a specimen.'
      using errcode = '42501';
  end if;

  v_details := coalesce(v_action.details, '{}'::jsonb);

  if v_action.status = 'rejected' then
    -- A refused specimen is drawn again, and only that: it cannot be sent
    -- or received before somebody has drawn it.
    if p_to_state <> 'collected' then
      raise exception 'A rejected specimen must be redrawn before it is %.', p_to_state
        using errcode = 'P0001';
    end if;
    v_redraw := true;
    v_from   := 0;
    v_details := (v_details - 'rejectedAt' - 'rejectedBy' - 'rejectedById'
                            - 'rejectionReason' - 'rejectionNotes')
      || jsonb_build_object(
           'rejectionHistory',
           coalesce(v_details -> 'rejectionHistory', '[]'::jsonb) || jsonb_build_array(jsonb_build_object(
             'rejectedAt',      v_details -> 'rejectedAt',
             'rejectedBy',      v_details -> 'rejectedBy',
             'rejectedById',    v_details -> 'rejectedById',
             'rejectionReason', v_details -> 'rejectionReason',
             'rejectionNotes',  v_details -> 'rejectionNotes',
             'redrawnAt',       to_jsonb(v_now)
           ))
         );
  else
    -- A result has already been entered: the specimen's journey is over.
    if not (v_action.status = any (v_states)) then
      raise exception 'That request is already %, so its specimen cannot be moved.',
        v_action.status using errcode = 'P0001';
    end if;
    v_from := coalesce(array_position(v_states, v_action.status), 1);
  end if;
  v_to := array_position(v_states, p_to_state);
  if v_to <= v_from then
    raise exception 'That specimen is already %.', v_action.status
      using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  update public.actions
     set status     = p_to_state,
         updated_at = v_now,
         details    = v_details || jsonb_build_object(
           p_to_state || 'At', v_now,
           p_to_state || 'By', coalesce(v_name, 'Staff'),
           p_to_state || 'ById', auth.uid()
         ) || case
                when nullif(trim(coalesce(p_notes, '')), '') is null then '{}'::jsonb
                else jsonb_build_object(p_to_state || 'Notes', trim(p_notes))
              end
           || case when v_redraw then jsonb_build_object('redrawnAt', v_now) else '{}'::jsonb end
   where id = v_action.id;
end;
$$;

comment on function public.advance_lab_specimen(uuid, text, text) is
  'Moves a lab request forward through collected, sent and received; a rejected specimen goes to collected again, its rejection filed under rejectionHistory. Forward only, and receiving is the laboratory''s.';
