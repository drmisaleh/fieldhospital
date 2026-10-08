-- A nurse sees the wards of the shift they are on.
--
-- The inpatient portal added the wards a nurse is rostered to from the
-- roster screen's selected shift - whichever shift that screen last showed
-- - and from all of the nurse's assignments, past and future alike. So a
-- nurse saw last week's ward, or a ward they work next month, depending on
-- what somebody had last opened on the roster.
--
-- my_current_ward_ids returns the wards of the signed-in user's shifts
-- that cover now, with half an hour either side for the handover; the
-- portal adds these to the wards on the user's profile.

create or replace function public.my_current_ward_ids()
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select distinct d.unit_id
    from public.shift_assignments a
    join public.shifts s on s.id = a.shift_id
    join public.shift_departments sd on sd.id = a.shift_department_id
    join public.departments d on d.id = sd.department_id
   where a.staff_id = auth.uid()
     and now() >= s.starts_at - interval '30 minutes'
     and now() < s.ends_at + interval '30 minutes'
     and lower(coalesce(d.unit_type, '')) = 'ward'
     and d.unit_id is not null;
$$;

revoke all on function public.my_current_ward_ids() from public, anon;
grant execute on function public.my_current_ward_ids() to authenticated;
