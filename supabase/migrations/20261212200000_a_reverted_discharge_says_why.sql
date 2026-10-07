-- A discharge is reverted with a reason, kept on the order it reopens.
--
-- Reverting a discharge undoes a clinical record: the encounter is open
-- again and the follow-up visit the discharge booked is deleted. The order
-- it reopens already kept who did it and when (revertedById, revertedAt);
-- it now keeps why, and the revert is refused without one. The app also
-- showed the button to administrators, while this function asks for
-- close_encounter: it now shows it to whoever holds that permission.
--
-- The body is 20261118100000's, with the reason. The one-argument version
-- is dropped rather than overloaded: PostgREST could not choose between a
-- (uuid) and a (uuid, text default null) for a call naming only the
-- encounter.

drop function if exists public.revert_encounter_discharge(uuid);

create or replace function public.revert_encounter_discharge(
  p_encounter_id uuid,
  p_reason       text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_closed     constant text[] := array['executed', 'completed', 'cancelled', 'discontinued'];
  v_enc        public.encounters%rowtype;
  v_follow     public.encounters%rowtype;
  v_has_follow boolean := false;
  v_order      public.actions%rowtype;
  v_reason     text := nullif(trim(p_reason), '');
begin
  if auth.uid() is null then
    raise exception 'Reverting a visit requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('close_encounter') then
    raise exception 'Reverting a discharge requires the close_encounter permission.'
      using errcode = '42501';
  end if;
  if v_reason is null then
    raise exception 'Say why the discharge is being reverted.'
      using errcode = '22023';
  end if;

  select * into v_enc from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Encounter % was not found.', p_encounter_id
      using errcode = 'P0002';
  end if;
  if v_enc.discharge_date_time is null and v_enc.disposition is null then
    raise exception 'This visit has not been ended, so there is nothing to revert.'
      using errcode = '22023';
  end if;

  -- The follow-up the discharge made: the one the encounter points at, else
  -- the newest encounter parented to it.
  if v_enc.follow_up_encounter_id is not null then
    select * into v_follow from public.encounters
     where id = v_enc.follow_up_encounter_id
       for update;
    v_has_follow := found;
  end if;
  if not v_has_follow then
    select * into v_follow from public.encounters
     where parent_encounter_id = v_enc.id
     order by "timestamp" desc
     limit 1
       for update;
    v_has_follow := found;
  end if;

  -- 1. The discharge, and the pointer, which has to go before the follow-up
  --    can. The encounter guard admits this: the caller holds close_encounter.
  update public.encounters
     set discharge_date_time    = null,
         disposition            = null,
         discharged_by_id       = null,
         referred_hospital_name = null,
         follow_up_encounter_id = null
   where id = v_enc.id;

  -- 2. The follow-up.
  if v_has_follow then
    delete from public.clinical_entries
     where encounter_id = v_follow.id
       and type = 'initialAssessment'
       and (payload ->> 'origin' = 'dischargeFollowUp'
            or created_at = v_follow."timestamp");
    begin
      delete from public.encounters where id = v_follow.id;
    exception when foreign_key_violation then
      raise exception
        'The % follow-up already has clinical records, so the visit was not reverted. Handle it from its own chart first.',
        v_follow.type
        using errcode = '23503';
    end;
  end if;

  -- 3. The order that discharge carried out is unfulfilled again - unless
  --    another has been opened since, which the one-open rule would refuse -
  --    and says who reverted it, when and why.
  select * into v_order from public.actions
   where category = 'disposition'
     and encounter_id = v_enc.id
     and status = 'executed'
   order by coalesce((details ->> 'executedAt')::timestamptz, updated_at) desc
   limit 1
     for update;

  if found and not exists (
    select 1 from public.actions
     where category = 'disposition'
       and encounter_id = v_enc.id
       and not (status = any(v_closed))
  ) then
    update public.actions
       set status     = case
                          when nullif(details ->> 'dispatchedAt', '') is not null
                            then 'dispatched'
                          else 'ordered'
                        end,
           details    = (coalesce(details, '{}'::jsonb)
                          - 'executedById' - 'executedAt' - 'execution')
                        || jsonb_build_object(
                             'revertedById', auth.uid()::text,
                             'revertedAt',   now(),
                             'revertReason', v_reason),
           updated_at = now()
     where id = v_order.id;
  end if;
end;
$$;

comment on function public.revert_encounter_discharge(uuid, text) is
  'Reopens a discharged encounter (close_encounter), deletes the follow-up it booked and reopens '
  'the disposition order, recording who, when and why on the order. A reason is required.';

revoke execute on function public.revert_encounter_discharge(uuid, text) from public, anon;
grant execute on function public.revert_encounter_discharge(uuid, text) to authenticated;
