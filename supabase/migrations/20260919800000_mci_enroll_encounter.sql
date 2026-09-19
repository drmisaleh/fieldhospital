-- Migration: 20260919800000_mci_enroll_encounter.sql
-- Description: Stored procedure to atomically enroll an existing ER encounter into an active MCI incident.

create or replace function public.enroll_encounter_in_mci(
  p_encounter_id uuid,
  p_incident_id  uuid default null,
  p_tag          text default null
) returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_incident_id uuid;
  v_tag_prefix  text;
  v_seq         int;
  v_tag         text;
  v_encounter   record;
begin
  -- Validate caller permission
  if not (
    public.has_permission('triage_patient') or
    public.has_permission('declare_mci') or
    public.has_permission('create_encounter')
  ) then
    raise exception 'Permission denied: triage_patient, declare_mci, or create_encounter required' using errcode = '42501';
  end if;

  -- Resolve active incident if not passed
  v_incident_id := p_incident_id;
  if v_incident_id is null then
    select id, tag_prefix into v_incident_id, v_tag_prefix
      from public.mci_incidents
     where stood_down_at is null
     limit 1;
  else
    select tag_prefix into v_tag_prefix
      from public.mci_incidents
     where id = v_incident_id;
  end if;

  if v_incident_id is null then
    raise exception 'No active MCI incident found' using errcode = 'P0002';
  end if;

  -- Lock and verify encounter
  select * into v_encounter from public.encounters where id = p_encounter_id for update;
  if not found then
    raise exception 'Encounter % not found', p_encounter_id using errcode = 'P0002';
  end if;

  -- Generate tag if not provided
  if p_tag is not null and trim(p_tag) <> '' then
    v_tag := upper(trim(p_tag));
  else
    update public.mci_incidents
       set casualty_seq = casualty_seq + 1
     where id = v_incident_id
     returning casualty_seq into v_seq;
    v_tag := coalesce(v_tag_prefix, 'MCI-') || lpad(v_seq::text, 3, '0');
  end if;

  -- Update encounter with MCI UUID and disaster casualty tag
  update public.encounters
     set mci_incident_id = v_incident_id,
         casualty_tag = v_tag
   where id = p_encounter_id;

  return jsonb_build_object(
    'encounter_id', p_encounter_id,
    'incident_id', v_incident_id,
    'casualty_tag', v_tag
  );
end $$;

grant execute on function public.enroll_encounter_in_mci(uuid, uuid, text) to authenticated;
