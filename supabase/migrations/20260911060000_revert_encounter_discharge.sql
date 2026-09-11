-- Migration: 20260911060000_revert_encounter_discharge.sql
-- Description: Revert an ended visit to in progress in one transaction.
--
-- The "cancel visit end" buttons deleted the follow-up encounter and then
-- cleared the discharge, as two separate requests. The delete failed whenever
-- the discharge had linked the follow-up - follow_up_encounter_id references
-- it with no ON DELETE rule, and execute_encounter_discharge always sets it -
-- or when the follow-up carried the visit-reason note the discharge wrote
-- onto it. The client swallowed that error and cleared the discharge anyway,
-- leaving the follow-up admission or appointment behind, and the disposition
-- order the discharge had carried out still reading "executed".
--
-- revert_encounter_discharge does it all or none of it:
--   - clears the discharge fields and the follow-up pointer;
--   - removes the follow-up the discharge created, with the visit-reason
--     note written in the same transaction as it (same timestamp). A
--     follow-up with any other clinical record refuses the revert rather
--     than lose it;
--   - reopens the disposition order the discharge carried out, to dispatched
--     if it had been dispatched, else ordered, and drops its execution
--     record, since that discharge no longer stands.
--
-- It takes close_encounter, the authority to discharge - reopening a
-- discharge is the same clinical decision (see guard_encounter_transitions).

create or replace function public.revert_encounter_discharge(p_encounter_id uuid)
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
begin
  if auth.uid() is null then
    raise exception 'Reverting a visit requires a signed-in user.'
      using errcode = '42501';
  end if;
  if not public.has_permission('close_encounter') then
    raise exception 'Reverting a discharge requires the close_encounter permission.'
      using errcode = '42501';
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
       and created_at = v_follow."timestamp";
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
  --    another has been opened since, which the one-open rule would refuse.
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
                             'revertedAt',   now()),
           updated_at = now()
     where id = v_order.id;
  end if;
end;
$$;

comment on function public.revert_encounter_discharge(uuid) is
  'Reverts an ended visit to in progress in one transaction: clears the '
  'discharge, removes the follow-up it created, and reopens the disposition '
  'order it carried out.';

revoke execute on function public.revert_encounter_discharge(uuid) from public, anon;
grant execute on function public.revert_encounter_discharge(uuid) to authenticated;

do $$
begin
  if to_regprocedure('public.revert_encounter_discharge(uuid)') is null then
    raise exception 'revert_encounter_discharge is missing after migration';
  end if;
end $$;
