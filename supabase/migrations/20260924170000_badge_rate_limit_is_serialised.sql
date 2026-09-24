-- _badge_rate_limited counted attempts and then inserted its own, with no
-- lock between: two attempts arriving together both saw the count below
-- the limit and both got through. The surrounding lockout bounded the
-- damage; the check itself is now serialised per key for the length of
-- the transaction, so the count a caller sees includes every attempt that
-- came before it. Otherwise unchanged from 20260912500000.
create or replace function public._badge_rate_limited(p_key text, p_limit int)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_count int;
begin
  perform pg_advisory_xact_lock(hashtext('badge_rate:' || p_key));

  select count(*) into v_count
    from public.badge_auth_attempts
   where key = p_key
     and attempted_at > now() - interval '1 minute';

  insert into public.badge_auth_attempts (key) values (p_key);

  if random() < 0.01 then
    delete from public.badge_auth_attempts where attempted_at < now() - interval '1 day';
  end if;

  return v_count >= p_limit;
end;
$$;

revoke execute on function public._badge_rate_limited(text, int) from public, anon, authenticated;
