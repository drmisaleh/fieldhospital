-- Migration: 20260917300000_lab_specimen_states.sql
-- Description: A lab order says where its specimen is.
--
-- An order has been requested or completed and nothing in between, so
-- everything before a result is one undifferentiated "pending". The portal
-- tells a clinician a request has been waiting three hours; it cannot tell
-- them whether nobody has drawn the blood yet or the tube is sitting on the
-- bench, and those are different telephone calls.
--
--   - Four states before a result: requested, collected, sent, received.
--     A laboratory that draws its own samples skips sent; the step is
--     optional, not out of order.
--   - Collecting and sending are ward work and receiving is the laboratory's,
--     so they are not the same permission. collect_specimen is new and
--     ungranted by default beyond the roles that already do this work.
--   - advance_lab_specimen is a function rather than a table write because
--     the actions policies give laboratory rows to enter_lab_results and
--     create_clinical_plan only (20260904120000). A nurse drawing blood holds
--     neither, and widening the table policy would hand them every other
--     column too. A narrow function grants exactly this.
--   - Forward only. A specimen that was marked collected by mistake is not
--     un-collected; the correction is a fresh order, because the tube is real
--     and somebody drew it.

-- ---------------------------------------------------------------------------
-- 1. Permission
-- ---------------------------------------------------------------------------
update public.roles
set permissions = (
  select array_agg(distinct code order by code)
  from unnest(permissions || array['collect_specimen']) as code
),
updated_at = now()
where id in ('admin', 'doctor', 'surgeon', 'nurse', 'labTech');

-- ---------------------------------------------------------------------------
-- 2. The states, and what may follow what
-- ---------------------------------------------------------------------------
create or replace function public.lab_specimen_states()
returns text[] language sql immutable as $$
  select array['requested', 'collected', 'sent', 'received']
$$;

comment on function public.lab_specimen_states() is
  'The states a lab order passes through before a result, in order. sent is optional.';

-- ---------------------------------------------------------------------------
-- 3. Advancing one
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
  v_action public.actions;
  v_from   int;
  v_to     int;
  v_states text[] := public.lab_specimen_states();
  v_name   text;
  v_now    timestamptz := now();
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

  v_from := coalesce(array_position(v_states, v_action.status), 1);
  v_to   := array_position(v_states, p_to_state);

  -- A result has already been entered: the specimen's journey is over.
  if not (v_action.status = any (v_states)) then
    raise exception 'That request is already %, so its specimen cannot be moved.',
      v_action.status using errcode = 'P0001';
  end if;
  if v_to <= v_from then
    raise exception 'That specimen is already %.', v_action.status
      using errcode = 'P0001';
  end if;

  select name into v_name from public.profiles where id = auth.uid();

  update public.actions
     set status     = p_to_state,
         updated_at = v_now,
         details    = coalesce(details, '{}'::jsonb) || jsonb_build_object(
           p_to_state || 'At', v_now,
           p_to_state || 'By', coalesce(v_name, 'Staff'),
           p_to_state || 'ById', auth.uid()
         ) || case
                when nullif(trim(coalesce(p_notes, '')), '') is null then '{}'::jsonb
                else jsonb_build_object(p_to_state || 'Notes', trim(p_notes))
              end
   where id = v_action.id;
end;
$$;

comment on function public.advance_lab_specimen(uuid, text, text) is
  'Moves a lab request forward through collected, sent and received. Forward only, and receiving is the laboratory''s.';
