-- The laboratory worklist reads what it shows, filtered here and in pages,
-- with each patient's identity beside each order.
--
-- The portal streamed every laboratory order ever placed. A read returns at
-- most 1000 rows (max_rows), with no order, so once there were more, open
-- STAT work could silently drop out of the queue - and it was read twice,
-- by two controllers, which could disagree. The patients behind the orders
-- came from a second whole-table stream with the same limit: a patient past
-- it showed as "Unknown Patient", with no age or sex, and no Enter results.
--
-- lab_live_orders returns, for whoever may see laboratory orders (as
-- actions_select allows them):
--   * every order not yet finished;
--   * every finished one still needing the laboratory - a critical value
--     not yet phoned through, or a second check;
--   * every result not yet signed off, for the results inbox;
--   * every order on an encounter in the working set the rest of the app
--     reads (active in the last 90 days), for its timeline;
--   * everything else touched in the last p_days days, for the completed
--     log;
-- each as its actions row, with "patient": the name, sex, date of birth and
-- casualty label the worklist and the result form need. The app reads it in
-- pages and again when actions change.

create or replace function public.lab_live_orders(p_days integer default 3)
returns setof jsonb
language sql
stable
security definer
set search_path = public
as $$
  select to_jsonb(a) || jsonb_build_object('patient', jsonb_build_object(
           'id', p.id,
           'name', p.name,
           'gender', p.gender,
           'date_of_birth', p.date_of_birth,
           'unidentified_label', p.unidentified_label,
           'is_unidentified', p.is_unidentified,
           'dob_is_estimated', p.dob_is_estimated,
           'blood_group', p.blood_group,
           'created_at', p.created_at,
           'updated_at', p.updated_at
         ))
    from public.actions a
    left join public.patients p on p.id = a.patient_id
   where a.category = 'laboratory'
     and public.is_active_user()
     and (public.has_permission('view_patient_chart')
          or public.has_permission('access_lab_portal')
          or public.has_permission('enter_lab_results')
          or public.has_permission('collect_specimen'))
     and (lower(a.status) not in ('completed', 'reported', 'cancelled', 'discontinued')
          or coalesce(a.details ->> 'secondCheckDue', 'false') = 'true'
          or (coalesce(a.details ->> 'criticalResult', 'false') = 'true'
              and coalesce(a.details ->> 'criticalCallbackAt', '') = '')
          or a.updated_at > now() - make_interval(days => greatest(coalesce(p_days, 3), 1))
          -- A result nobody has signed off yet, for the results inbox.
          or (lower(a.status) in ('completed', 'reported')
              and coalesce(a.details ->> 'resultReviewedAt', '') = '')
          -- Every order on an encounter in the working set the rest of the
          -- app reads (active in the last 90 days), for its timeline.
          or exists (select 1 from public.encounters e
                      where e.id = a.encounter_id
                        and e.active_until >= now() - interval '90 days'))
   order by a.id
$$;

revoke execute on function public.lab_live_orders(integer) from public, anon;
grant execute on function public.lab_live_orders(integer) to authenticated, service_role;

comment on function public.lab_live_orders(integer) is
  'The laboratory worklist: open orders, finished ones still needing a call-back, second check or sign-off, the working set''s encounters and the last few days. Each row is the actions row with its patient''s identity. Read in pages.';

create index if not exists actions_lab_open_idx
  on public.actions (id)
  where category = 'laboratory'
    and lower(status) not in ('completed', 'reported', 'cancelled', 'discontinued');
