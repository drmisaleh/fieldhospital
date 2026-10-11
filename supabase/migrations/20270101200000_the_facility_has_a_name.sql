-- The facility has a name. It was "ICRC Field Hospital" in the app's own
-- text; now hospital_settings keeps it, whoever configures the facility sets
-- it, and the title bar, the login screen and every printout read it.
-- "Field Hospital" until it is set.

alter table public.hospital_settings
  add column if not exists facility_name text not null default 'Field Hospital'
  constraint hospital_settings_facility_name_fits check (length(trim(facility_name)) between 1 and 80);

comment on column public.hospital_settings.facility_name is
  'The facility''s name, as the app shows and prints it. Set through set_facility_name.';

create or replace function public.set_facility_name(p_name text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text := trim(coalesce(p_name, ''));
begin
  if auth.uid() is null then
    raise exception 'Sign in to name the facility.' using errcode = '42501';
  end if;
  if not public.has_permission('configure_facility') then
    raise exception 'Naming the facility is for whoever configures it.' using errcode = '42501';
  end if;
  if v_name = '' then
    raise exception 'The facility needs a name.' using errcode = '22023';
  end if;
  if length(v_name) > 80 then
    raise exception 'A facility name is 80 characters at most.' using errcode = '22023';
  end if;
  update public.hospital_settings
     set facility_name = v_name,
         updated_at    = now(),
         updated_by    = auth.uid()
   where id;
end;
$$;

comment on function public.set_facility_name(text) is
  'Names the facility (configure_facility).';

revoke execute on function public.set_facility_name(text) from public, anon;
grant execute on function public.set_facility_name(text) to authenticated;
