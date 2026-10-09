-- The vitals in play are read whole.
--
-- The app kept every vital sign it could see in one table stream
-- (getAllVitalsStream), and a table stream returns at most 1000 rows
-- (config.toml max_rows): past that, an arbitrary 1000 were kept and the
-- ward board, NEWS, the overdue-vitals signals, the ER and OPD cards and a
-- dose's hold-parameter check read "no reading" for the rest.
--
-- Every one of those reads either the latest set of an open visit or the
-- last day's readings. live_vitals returns exactly those - the vitals of a
-- visit not discharged or cancelled, and any taken in the last 48 hours -
-- and the app pages through it (_allPages), so none is cut off and the
-- list does not grow with every closed admission.
--
-- It runs as the caller (security invoker), so vitals' own select policy
-- decides what each user sees, as the stream did. It returns the table's
-- row type, so a column added to vitals comes with it.
--
-- DATABASE IMPACT
--   function  live_vitals() new, invoker, stable
--   index     vitals ("timestamp" desc) for the 48-hour half
--   tables / data / RLS  none

create index if not exists vitals_timestamp_idx on public.vitals ("timestamp" desc);

create or replace function public.live_vitals()
returns setof public.vitals
language sql
stable
security invoker
set search_path = public
as $$
  select v.*
    from public.vitals v
   where v."timestamp" > now() - interval '48 hours'
      or exists (
           select 1 from public.encounters e
            where e.id = v.encounter_id
              and e.discharge_date_time is null
              and e.cancelled_at is null)
   order by v."timestamp" desc, v.id;
$$;

comment on function public.live_vitals() is
  'The vitals of every open visit and any taken in the last 48 hours, newest first; '
  'read in pages by the app in place of a capped whole-table stream.';

revoke execute on function public.live_vitals() from public, anon;
grant execute on function public.live_vitals() to authenticated, service_role;
