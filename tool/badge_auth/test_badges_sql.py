"""Exercises the badge/PIN migration against the local Supabase database."""
import hashlib, json, subprocess, sys, urllib.request, urllib.error
import json as _json, subprocess as _sp

def _local_keys():
    """Keys of the local stack from `supabase status`; never hardcoded."""
    out = _sp.run(['supabase', 'status', '-o', 'json'], capture_output=True, text=True).stdout
    return _json.loads(out[out.index('{'):])

C = 'supabase_db_icrc_fieldhospital'
API = 'http://127.0.0.1:54321'
SR = _local_keys()['SERVICE_ROLE_KEY']
failures = []

def psql(sql, role=None, sub=None):
    pre = ''
    if role:
        pre += f"set local role {role};"
    if sub:
        claims = json.dumps({'sub': sub, 'role': 'authenticated'})
        pre += f"select set_config('request.jwt.claims', '{claims}', true) \\g /dev/null\n"
    full = f"begin;\n{pre}\n{sql};\ncommit;"
    r = subprocess.run(['docker', 'exec', '-i', C, 'psql', '-U', 'postgres', '-Atq', '-v', 'ON_ERROR_STOP=1'],
                       input=full, capture_output=True, text=True)
    out = [l for l in r.stdout.splitlines() if l.strip()]
    return r.returncode, (out[-1] if out else ''), r.stderr.strip()

def ok(sql, **kw):
    code, out, err = psql(sql, **kw)
    if code != 0:
        raise SystemExit(f'UNEXPECTED ERROR for {sql!r}: {err}')
    return out

def js(sql, **kw):
    return json.loads(ok(sql, **kw))

def check(name, cond, detail=''):
    print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else f'  -> {detail}'))
    if not cond:
        failures.append(name)

def expect_error(name, sql, fragment, **kw):
    code, out, err = psql(sql, **kw)
    check(name, code != 0 and fragment.lower() in err.lower(), err or out)

def create_user(email):
    body = json.dumps({'email': email, 'password': 'Passw0rd!x', 'email_confirm': True}).encode()
    req = urllib.request.Request(f'{API}/auth/v1/admin/users', data=body, method='POST',
                                 headers={'apikey': SR, 'Authorization': f'Bearer {SR}', 'Content-Type': 'application/json'})
    try:
        urllib.request.urlopen(req).read()
    except urllib.error.HTTPError:
        pass  # already exists on a rerun
    return ok(f"select id from auth.users where email = '{email}'")

sha = lambda s: hashlib.sha256(s.encode()).hexdigest()
def reset_rl():
    ok('delete from public.badge_auth_attempts')

admin = create_user('badge.admin@test.local')
nurse = create_user('badge.nurse@test.local')
ok(f"""insert into public.profiles (id, name, email, role, is_active) values
 ('{admin}', 'Admin Tester', 'badge.admin@test.local', 'admin', true),
 ('{nurse}', 'Nurse Tester', 'badge.nurse@test.local', 'nurse', true)
 on conflict (id) do update set role = excluded.role, is_active = true""")
ok(f"delete from public.staff_credentials where user_id in ('{admin}','{nurse}')")
ok(f"delete from public.staff_badges where user_id in ('{admin}','{nurse}')")
ok(f"delete from public.audit_events where entity_type = 'staff_credentials' and entity_id = '{nurse}'")
reset_rl()

# --- permissions ---------------------------------------------------------
expect_error('nurse cannot issue a badge', f"select public.issue_badge('{nurse}')", 'permission', role='authenticated', sub=nurse)
expect_error('client cannot read staff_credentials', 'select count(*) from public.staff_credentials', 'permission denied', role='authenticated', sub=nurse)
expect_error('client cannot read staff_badges', 'select count(*) from public.staff_badges', 'permission denied', role='authenticated', sub=nurse)
expect_error('client cannot call badge_resolve', "select public.badge_resolve('x', null, null, 'd')", 'permission denied', role='authenticated', sub=nurse)
expect_error('anon cannot call badge_verify_pin', "select public.badge_verify_pin('x', null, null, '1357', 'd')", 'permission denied', role='anon')
expect_error('client cannot call the audit helper', f"select public._credential_audit('{nurse}', 'x', 'y')", 'permission denied', role='authenticated', sub=nurse)
expect_error('nurse cannot read the overview', 'select public.staff_credential_overview()', 'permission', role='authenticated', sub=nurse)

# --- issuing -------------------------------------------------------------
badge = js(f"select public.issue_badge('{nurse}', 'test card')", role='authenticated', sub=admin)
check('issue_badge returns a 43-char token', len(badge['token']) == 43, badge)
check('issue_badge returns an 8-char backup code', len(badge['manualCode']) == 8 and all(c in 'ABCDEFGHJKMNPQRSTUVWXYZ23456789' for c in badge['manualCode']), badge)
check('badge number format', badge['badgeNo'].startswith('B-') and len(badge['badgeNo']) >= 6, badge)
stored = ok(f"select token_hash from public.staff_badges where id = '{badge['badgeId']}'")
check('only the hash is stored', stored == sha(badge['token']) and badge['token'] not in stored)

# --- PIN rules -----------------------------------------------------------
expect_error('run rejected', "select public.set_my_pin(null, '1234')", 'straight run', role='authenticated', sub=nurse)
expect_error('descending run rejected', "select public.set_my_pin(null, '9876')", 'straight run', role='authenticated', sub=nurse)
expect_error('repeat rejected', "select public.set_my_pin(null, '7777')", 'repeated', role='authenticated', sub=nurse)
expect_error('letters rejected', "select public.set_my_pin(null, '12a4')", '4 to 6 digits', role='authenticated', sub=nurse)
expect_error('too long rejected', "select public.set_my_pin(null, '1357913')", '4 to 6 digits', role='authenticated', sub=nurse)
ok("select public.set_my_pin(null, '2580')", role='authenticated', sub=nurse)
check('PIN stored as bcrypt', ok(f"select pin_hash like '$2a$%' from public.staff_credentials where user_id = '{nurse}'") == 't')
expect_error('change needs the current PIN', "select public.set_my_pin('1111', '3691')", 'current PIN is incorrect', role='authenticated', sub=nurse)
ok("select public.set_my_pin('2580', '3691')", role='authenticated', sub=nurse)
expect_error('new PIN must differ', "select public.set_my_pin('3691', '3691')", 'must differ', role='authenticated', sub=nurse)
status = js('select public.my_credential_status()', role='authenticated', sub=nurse)
check('my_credential_status reports PIN and badge', status['hasPin'] and status['pinLength'] == 4 and status['badgeNo'] == badge['badgeNo'], status)

# --- resolve -------------------------------------------------------------
th = sha(badge['token'])
r = js(f"select public.badge_resolve('{th}', null, null, 'dev-1')", role='service_role')
check('resolve by QR token', r['status'] == 'ok' and r['userId'] == nurse and r['name'] == 'Nurse Tester' and r['pinLength'] == 4 and r['roleName'], r)
r = js(f"select public.badge_resolve(null, '{badge['badgeNo'].lower()}', '{sha(badge['manualCode'])}', 'dev-1')", role='service_role')
check('resolve by badge number + backup code', r['status'] == 'ok' and r['userId'] == nurse, r)
r = js(f"select public.badge_resolve(null, '{badge['badgeNo']}', '{sha('AAAAAAAA')}', 'dev-1')", role='service_role')
check('wrong backup code is unknown', r['status'] == 'badge_unknown', r)
r = js(f"select public.badge_resolve('{sha('nope')}', null, null, 'dev-1')", role='service_role')
check('unknown token', r['status'] == 'badge_unknown', r)
check('resolve does not leak email', 'email' not in js(f"select public.badge_resolve('{th}', null, null, 'dev-1')", role='service_role'))

# --- verify + lockout -----------------------------------------------------
reset_rl()
verify = lambda pin, dev='dev-1': js(f"select public.badge_verify_pin('{th}', null, null, '{pin}', '{dev}')", role='service_role')
lefts = [verify('0000').get('attemptsLeft') for _ in range(4)]
check('attempts count down', lefts == [4, 3, 2, 1], lefts)
r = verify('0000')
check('fifth failure locks', r['status'] == 'locked' and r['lockedUntil'], r)
mins = float(ok(f"select extract(epoch from locked_until - now()) / 60 from public.staff_credentials where user_id = '{nurse}'"))
check('first lock is about 15 minutes', 14 < mins <= 15.1, mins)
r = verify('3691')
check('correct PIN refused while locked', r['status'] == 'locked', r)
r = js(f"select public.badge_resolve('{th}', null, null, 'dev-1')", role='service_role')
check('resolve reports the lock', r['lockedUntil'] is not None, r)
ok(f"select public.unlock_staff_pin('{nurse}')", role='authenticated', sub=admin)
r = verify('3691')
check('correct PIN after unlock', r['status'] == 'ok' and r['email'] == 'badge.nurse@test.local', r)
check('success resets the counter', verify('0000').get('attemptsLeft') == 4)
verify('3691')
# second lockout doubles
reset_rl()
for _ in range(5): r = verify('0000')
ok(f"update public.staff_credentials set locked_until = now() - interval '1 second' where user_id = '{nurse}'")
reset_rl()
for _ in range(5): r = verify('0000')
mins = float(ok(f"select extract(epoch from locked_until - now()) / 60 from public.staff_credentials where user_id = '{nurse}'"))
check('second consecutive lock doubles to 30 minutes', 29 < mins <= 30.1, mins)
ok(f"select public.unlock_staff_pin('{nurse}')", role='authenticated', sub=admin)

# --- rate limit ------------------------------------------------------------
reset_rl()
statuses = [verify('0000' if i % 2 else '3691', dev=f'dev-{i}')['status'] for i in range(11)]
check('11th verify for one person in a minute is rate limited', statuses[-1] == 'rate_limited' and 'rate_limited' not in statuses[:-1], statuses)
reset_rl()
statuses = [js(f"select public.badge_resolve('{th}', null, null, 'dev-x')", role='service_role')['status'] for _ in range(31)]
check('31st resolve from one device in a minute is rate limited', statuses[-1] == 'rate_limited' and statuses[-2] == 'ok', statuses[-3:])
reset_rl()
ok(f"select public.unlock_staff_pin('{nurse}')", role='authenticated', sub=admin)

# --- temporary PIN ---------------------------------------------------------
temp = ok(f"select public.admin_reset_pin('{nurse}')", role='authenticated', sub=admin)
check('temporary PIN is 6 acceptable digits', len(temp) == 6 and temp.isdigit() and ok(f"select public._pin_problem('{temp}') is null") == 't', temp)
r = verify(temp)
check('temporary PIN signs in and asks for a change', r['status'] == 'ok' and r['mustChangePin'] is True, r)
ok("select public.set_my_pin(null, '4826')", role='authenticated', sub=nurse)
check('replacing it clears the flag', js('select public.my_credential_status()', role='authenticated', sub=nurse)['mustChangePin'] is False)

# --- reissue, revoke, disable ------------------------------------------------
reset_rl()
badge2 = js(f"select public.issue_badge('{nurse}')", role='authenticated', sub=admin)
r = js(f"select public.badge_resolve('{th}', null, null, 'dev-1')", role='service_role')
check('reissue revokes the old card', r['status'] == 'badge_revoked', r)
th2 = sha(badge2['token'])
check('new card works', js(f"select public.badge_resolve('{th2}', null, null, 'dev-1')", role='service_role')['status'] == 'ok')
check('one active badge per person', ok(f"select count(*) from public.staff_badges where user_id = '{nurse}' and revoked_at is null") == '1')
expect_error('revoke needs a reason', f"select public.revoke_badge('{badge2['badgeId']}', '  ')", 'reason', role='authenticated', sub=admin)
ok(f"select public.revoke_badge('{badge2['badgeId']}', 'Lost on ward 3')", role='authenticated', sub=admin)
check('revoked card refused', js(f"select public.badge_resolve('{th2}', null, null, 'dev-1')", role='service_role')['status'] == 'badge_revoked')
expect_error('cannot revoke twice', f"select public.revoke_badge('{badge2['badgeId']}', 'again')", 'already revoked', role='authenticated', sub=admin)
badge3 = js(f"select public.issue_badge('{nurse}')", role='authenticated', sub=admin)
ok(f"update public.profiles set is_active = false where id = '{nurse}'")
check('disabled account refused', js(f"select public.badge_resolve('{sha(badge3['token'])}', null, null, 'dev-1')", role='service_role')['status'] == 'account_disabled')
expect_error('no badge for a disabled account', f"select public.issue_badge('{nurse}')", 'disabled account', role='authenticated', sub=admin)
ok(f"update public.profiles set is_active = true where id = '{nurse}'")

# --- overview + audit ---------------------------------------------------------
ov = js('select public.staff_credential_overview()', role='authenticated', sub=admin)
row = next((x for x in ov if x['userId'] == nurse), None)
check('overview lists the nurse with badge and PIN', row and row['hasPin'] and row['badgeNo'] == badge3['badgeNo'], row)
check('overview has no hashes', 'hash' not in json.dumps(ov))
ok(f"select public.badge_record_switch('{nurse}', '{admin}', 'dev-1', '{badge3['badgeNo']}')", role='service_role')
ok(f"select public.badge_record_switch('{nurse}', '{nurse}', 'dev-1', '{badge3['badgeNo']}')", role='service_role')
ok(f"select public.badge_record_switch('{nurse}', null, 'dev-1', '{badge3['badgeNo']}')", role='service_role')
actions = ok(f"select string_agg(distinct action, ',' order by action) from public.audit_events where entity_type = 'staff_credentials' and entity_id = '{nurse}'")
want = {'badge_auth_failed', 'badge_issued', 'badge_revoked', 'pin_locked', 'pin_reset', 'pin_set', 'pin_unlocked', 'user_switched', 'badge_unlock', 'badge_sign_in'}
check('audit trail covers every credential event', want <= set(actions.split(',')), actions)
sw = js(f"select changes from public.audit_events where entity_id = '{nurse}' and action = 'user_switched' limit 1")
check('switch audit names both people', sw == {'activeUser': {'from': 'Admin Tester', 'to': 'Nurse Tester'}}, sw)
check('failed attempts audited against the device', ok(f"select user_name from public.audit_events where entity_id = '{nurse}' and action = 'badge_auth_failed' limit 1") == 'Shared device dev-1')
check('audit trail readable only with view_audit_logs', ok("select count(*) from public.audit_events where entity_type = 'staff_credentials'", role='authenticated', sub=nurse) == '0')

print(f"\n{len(failures)} failure(s)")
sys.exit(1 if failures else 0)
