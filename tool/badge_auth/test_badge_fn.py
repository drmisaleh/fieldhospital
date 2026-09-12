"""End-to-end test of the badge-auth edge function on the local stack."""
import base64, json, subprocess, sys, time, urllib.request, urllib.error
import json as _json, subprocess as _sp

def _local_keys():
    """Keys of the local stack from `supabase status`; never hardcoded."""
    out = _sp.run(['supabase', 'status', '-o', 'json'], capture_output=True, text=True).stdout
    return _json.loads(out[out.index('{'):])

C = 'supabase_db_icrc_fieldhospital'
API = 'http://127.0.0.1:54321'
ANON = _local_keys()['ANON_KEY']
FN = f'{API}/functions/v1/badge-auth'
failures = []

def check(name, cond, detail=''):
    print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else f'  -> {detail}'))
    if not cond: failures.append(name)

def post(url, body, token=ANON, extra=None):
    headers = {'apikey': ANON, 'Authorization': f'Bearer {token}', 'Content-Type': 'application/json', **(extra or {})}
    req = urllib.request.Request(url, data=json.dumps(body).encode(), method='POST', headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, json.loads(r.read() or b'null')
    except urllib.error.HTTPError as e:
        raw = e.read()
        try: return e.code, json.loads(raw)
        except Exception: return e.code, raw.decode()

def psql(sql, role=None, sub=None):
    pre = ''
    if role: pre += f"set local role {role};"
    if sub: pre += "select set_config('request.jwt.claims', '" + json.dumps({'sub': sub, 'role': 'authenticated'}) + "', true) \\g /dev/null\n"
    r = subprocess.run(['docker', 'exec', '-i', C, 'psql', '-U', 'postgres', '-Atq', '-v', 'ON_ERROR_STOP=1'],
                       input=f"begin;\n{pre}\n{sql};\ncommit;", capture_output=True, text=True)
    if r.returncode: raise SystemExit(r.stderr)
    out = [l for l in r.stdout.splitlines() if l.strip()]
    return out[-1] if out else ''

def jwt_sub(token):
    payload = token.split('.')[1]
    payload += '=' * (-len(payload) % 4)
    return json.loads(base64.urlsafe_b64decode(payload))['sub']

# Wait for the function to come up.
for _ in range(60):
    status, _ = post(FN, {'action': 'nope'})
    if status == 400: break
    time.sleep(2)
else:
    raise SystemExit('badge-auth did not start')

admin = psql("select id from auth.users where email = 'badge.admin@test.local'")
nurse = psql("select id from auth.users where email = 'badge.nurse@test.local'")
psql(f"update public.profiles set is_active = true where id = '{nurse}'")
badge = json.loads(psql(f"select public.issue_badge('{nurse}')", role='authenticated', sub=admin))
psql(f"select public.admin_reset_pin('{nurse}')", role='authenticated', sub=admin)
psql("select public.set_my_pin(null, '5829')", role='authenticated', sub=nurse)
psql('delete from public.badge_auth_attempts')

s, r = post(FN, {'action': 'resolve', 'badgeToken': badge['token'], 'deviceId': 'ward-3-tablet'})
check('resolve: 200 with identity', s == 200 and r['userId'] == nurse and r['name'] == 'Nurse Tester' and r['pinLength'] == 4, (s, r))
check('resolve: no email or hashes returned', 'email' not in r and 'hash' not in json.dumps(r), r)

code = badge['manualCode']
s, r = post(FN, {'action': 'resolve', 'badgeNo': badge['badgeNo'].replace('B-', 'b '), 'manualCode': f'{code[:4].lower()}-{code[4:]}', 'deviceId': 'ward-3-tablet'})
check('resolve by typed number and backup code (case and dashes ignored)', s == 200 and r.get('userId') == nurse, (s, r))

s, r = post(FN, {'action': 'resolve', 'badgeToken': 'short', 'deviceId': 'x'})
check('malformed token: 404 badge_unknown', s == 404 and r['error']['code'] == 'badge_unknown', (s, r))

s, r = post(FN, {'action': 'authenticate', 'badgeToken': badge['token'], 'pin': '1357', 'deviceId': 'ward-3-tablet'})
check('wrong PIN: 401 with attempts left', s == 401 and r['error']['code'] == 'pin_incorrect' and r['error']['attemptsLeft'] == 4, (s, r))

# The outgoing user: the admin, signed in with a password on the same tablet.
s, admin_session = post(f'{API}/auth/v1/token?grant_type=password', {'email': 'badge.admin@test.local', 'password': 'Passw0rd!x'})
check('admin password sign-in (setup)', s == 200, (s, admin_session))

s, r = post(FN, {'action': 'authenticate', 'badgeToken': badge['token'], 'pin': '5829', 'deviceId': 'ward-3-tablet',
                 'previousAccessToken': admin_session['access_token']})
check('correct PIN: 200 with a session', s == 200 and r.get('accessToken') and r.get('refreshToken'), (s, r))
nurse_token = r.get('accessToken', '')
check('session belongs to the badge owner', nurse_token and jwt_sub(nurse_token) == nurse)

s, st = post(f'{API}/rest/v1/rpc/my_credential_status', {}, token=nurse_token)
check('new session works under RLS (auth.uid() is the nurse)', s == 200 and st.get('badgeNo') == badge['badgeNo'], (s, st))

s, r = post(f'{API}/auth/v1/token?grant_type=refresh_token', {'refresh_token': admin_session['refresh_token']})
check('outgoing session revoked on the server', s >= 400, (s, r))

last = json.loads(psql(f"select jsonb_build_object('action', action, 'changes', changes, 'reason', reason) from public.audit_events where entity_id = '{nurse}' order by recorded_at desc limit 1"))
check('switch audited with both names and the device', last['action'] == 'user_switched' and last['changes'] == {'activeUser': {'from': 'Admin Tester', 'to': 'Nurse Tester'}} and 'ward-3-tablet' in last['reason'], last)

psql('delete from public.badge_auth_attempts')
for i in range(5):
    s, r = post(FN, {'action': 'authenticate', 'badgeToken': badge['token'], 'pin': '1357', 'deviceId': 'ward-3-tablet'})
check('fifth wrong PIN: 423 locked with a time', s == 423 and r['error']['code'] == 'locked' and r['error']['lockedUntil'], (s, r))
s, r = post(FN, {'action': 'authenticate', 'badgeToken': badge['token'], 'pin': '5829', 'deviceId': 'ward-3-tablet'})
check('right PIN while locked: still 423', s == 423, (s, r))
psql(f"select public.unlock_staff_pin('{nurse}')", role='authenticated', sub=admin)

psql(f"select public.revoke_badge('{badge['badgeId']}', 'e2e test')", role='authenticated', sub=admin)
s, r = post(FN, {'action': 'resolve', 'badgeToken': badge['token'], 'deviceId': 'ward-3-tablet'})
check('revoked badge: 410', s == 410 and r['error']['code'] == 'badge_revoked', (s, r))

s, r = post(FN, {'action': 'authenticate', 'badgeToken': badge['token'], 'pin': 'abcd', 'deviceId': 'x'})
check('non-numeric PIN rejected before the database', s == 401, (s, r))

print(f'\n{len(failures)} failure(s)')
sys.exit(1 if failures else 0)
