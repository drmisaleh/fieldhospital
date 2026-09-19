-- Multi-incident declaration, on-the-fly incident addition, and daily sequential tag prefixing.
-- Replaces declare_mci_incident to:
-- 1. Generate unique daily-sequenced tag prefix (e.g. MCI-19SEP-01-, MCI-19SEP-02-) preventing
--    casualty tag collisions if multiple MCIs are declared on the same day.
-- 2. Allow custom p_tag_prefix parameter if provided by operator.
-- 3. Accept p_events JSONB array to atomically insert one or more initial incidents into mci_events.

drop function if exists public.declare_mci_incident(text, text, text);
drop function if exists public.declare_mci_incident(text, text, text, text, jsonb);

create or replace function public.declare_mci_incident(
  p_name text,
  p_incident_type text default 'other',
  p_notes text default null,
  p_tag_prefix text default null,
  p_events jsonb default null
) returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_incident_id uuid;
  v_user_id     uuid;
  v_user_name   text;
  v_prefix      text;
  v_day_seq     int;
  v_event_elem  jsonb;
begin
  if not public.has_permission('declare_mci') then
    raise exception 'Permission denied: declare_mci required' using errcode = '42501';
  end if;

  if exists (select 1 from public.mci_incidents where stood_down_at is null) then
    raise exception 'A live MCI incident is already active';
  end if;

  v_user_id := auth.uid();
  select coalesce(raw_user_meta_data->>'full_name', email, 'Unknown')
    into v_user_name
    from auth.users
   where id = v_user_id;

  -- Tag Prefix: custom if provided, otherwise daily-sequenced (e.g. MCI-19SEP-01-, MCI-19SEP-02-)
  if p_tag_prefix is not null and trim(p_tag_prefix) <> '' then
    v_prefix := upper(trim(p_tag_prefix));
    if not v_prefix like '%-' then
      v_prefix := v_prefix || '-';
    end if;
  else
    select count(*) + 1 into v_day_seq
      from public.mci_incidents
     where (declared_at at time zone 'UTC')::date = (now() at time zone 'UTC')::date;

    v_prefix := upper('MCI-' || to_char(now(), 'DDMON') || '-' || lpad(v_day_seq::text, 2, '0') || '-');
  end if;

  insert into public.mci_incidents (
    name,
    incident_type,
    notes,
    tag_prefix,
    casualty_seq,
    declared_at,
    declared_by_id,
    declared_by
  ) values (
    trim(p_name),
    p_incident_type::public.mci_incident_type,
    nullif(trim(p_notes), ''),
    v_prefix,
    0,
    now(),
    v_user_id,
    coalesce(v_user_name, 'Staff')
  ) returning id into v_incident_id;

  -- Insert child incidents: if p_events array is provided, insert each event;
  -- otherwise insert the single primary incident.
  if p_events is not null and jsonb_typeof(p_events) = 'array' and jsonb_array_length(p_events) > 0 then
    for v_event_elem in select * from jsonb_array_elements(p_events)
    loop
      insert into public.mci_events (
        mci_incident_id,
        name,
        incident_type,
        notes,
        declared_by_id,
        declared_by
      ) values (
        v_incident_id,
        coalesce(nullif(trim(v_event_elem->>'name'), ''), trim(p_name)),
        coalesce(nullif(trim(v_event_elem->>'incident_type'), ''), 'other')::public.mci_incident_type,
        nullif(trim(v_event_elem->>'notes'), ''),
        v_user_id,
        coalesce(v_user_name, 'Staff')
      );
    end loop;
  else
    insert into public.mci_events (
      mci_incident_id,
      name,
      incident_type,
      notes,
      declared_by_id,
      declared_by
    ) values (
      v_incident_id,
      trim(p_name),
      p_incident_type::public.mci_incident_type,
      nullif(trim(p_notes), ''),
      v_user_id,
      coalesce(v_user_name, 'Staff')
    );
  end if;

  return v_incident_id;
end $$;

grant execute on function public.declare_mci_incident(text, text, text, text, jsonb) to authenticated;
