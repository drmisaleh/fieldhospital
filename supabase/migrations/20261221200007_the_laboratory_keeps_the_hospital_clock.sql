-- The laboratory's day and its draw times are the hospital's.
--
-- sweep_lab_draws told the bench to draw "at 03:00 UTC" for the 06:00
-- bloods: it now gives the time by the hospital's clock
-- (hospital_settings.time_zone), the one the ward ordered them by. The app's
-- worklist reads the same zone for its "Today" and "Yesterday".

create or replace function public.sweep_lab_draws(p_lookback interval DEFAULT '12:00:00'::interval)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $$
declare
  v_sent    integer := 0;
  v_lab     uuid[] := public.users_with_permission('enter_lab_results');
  -- The hospital's clock (hospital_settings.time_zone, 20261220200007).
  v_zone    text := coalesce((select time_zone from public.hospital_settings limit 1), 'UTC');
  r         record;
begin
  for r in
    select a.id, a.patient_id, a.encounter_id, a.title, a.priority,
           public.lab_draw_at(a.details) as draw_at,
           p.name as patient_name
      from public.actions a
      left join public.patients p on p.id = a.patient_id
     where a.category = 'laboratory'
       and lower(a.status) = 'requested'
       and public.lab_draw_at(a.details) <= now() + interval '30 minutes'
       and public.lab_draw_at(a.details) > now() - p_lookback
  loop
    v_sent := v_sent + public.notify_users(
      p_recipients    => v_lab,
      p_category      => 'lab_order',
      p_severity      => case when r.priority::text in ('stat', 'emergency') then 'warning' else 'info' end,
      p_title         => 'Lab request: ' || r.title,
      p_body          => 'For ' || coalesce(r.patient_name, 'a patient') || ' - draw at '
                         || to_char(r.draw_at at time zone v_zone, 'HH24:MI') || '.',
      p_dedupe_suffix => r.id::text,
      p_patient_id    => r.patient_id,
      p_encounter_id  => r.encounter_id,
      p_source_table  => 'actions',
      p_source_id     => r.id,
      p_action_route  => '/lab-portal'
    );
  end loop;
  return v_sent;
end;
$$;
