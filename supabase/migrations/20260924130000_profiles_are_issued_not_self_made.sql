-- Anyone holding the anon key could call auth signup, get a session with no
-- confirmation, and insert their own profiles row as 'doctor' or 'nurse':
-- the insert policy allowed a self-insert into any role that did not grant
-- admin powers, and those roles carry create_encounter, record_vitals and
-- prescribe_medication, with every patient readable by any active profile.
--
-- Accounts are issued by a manage_users holder through create-user-account,
-- which writes the profile itself with the service role. Nothing else
-- creates one. The client no longer fabricates a 'nurse' profile on first
-- login either; an account with no profile is refused with a message that
-- says whom to ask.

drop policy if exists profiles_insert on public.profiles;
create policy profiles_insert on public.profiles for insert with check (
  public.has_permission('manage_users')
);
