# Shared Clinical Device Authentication — Badge + PIN Switch User

Status: implemented 2026-09-12 (all phases). §10 records where the build
departs from the proposal below, how it was tested, and how to deploy and run it.

Companion documents: `patient-tabs-design.md` (the workspace state this must
keep alive), `pharmacy-portal-design.md` (server-function and audit
conventions this follows).

## Goal

One tablet is carried on the ward round and handed from doctor to nurse to
pharmacist. The open patient chart, the open encounter, the tab strip and any
half-filled form must stay exactly where they are while the *authenticated
person* changes. The switch has to be faster than unlocking a phone:

```
Switch User → camera → scan badge → "Hello, Dr. Smith" → 4–6 digit PIN → done
```

Everything the new person then documents is attributed to them, enforced by
the database, not by the UI.

This is explicitly **not** logout followed by login. The login screen, the
route redirect to `/login`, and the teardown of controllers and streams that
happen on logout are all avoided.

## 1. Where the code is today

What the design has to respect:

- **Identity is the JWT.** 116 policies across 26 migrations use `auth.uid()`,
  and every server function written since the fluid work stamps the actor
  from `auth.uid()` (`record_infusion_event`, `dispense_medication`,
  `execute_disposition_order`, …). A client-side "current user" override
  would leave RLS and the audit trail attributed to whoever logged the tablet
  in that morning. The switch therefore **must replace the Supabase session**
  with one that belongs to the scanned staff member.
- **The client survives a session swap.** `supabase-2.8.0`'s
  `SupabaseClient._listenForAuthEvents` calls `realtime.setAuth(token)` on
  `signedIn` and `tokenRefreshed`, and only falls back to the anon key on
  `signedOut`. So calling `auth.setSession(refreshToken)` for a different
  user keeps every open realtime channel and re-authorises it. `signOut()`
  is what tears channels down, and is what the router redirect keys on
  (`app_router.dart:115`), so it is never called during a switch.
- **The app already reacts to a changed user.** `SupabaseAuthService` listens
  to `onAuthStateChange`, loads the profile, and publishes it;
  `AuthController.onInit` mirrors that into `user.value`, refreshes the user
  cache and role matrix; `NotificationController` rebinds its stream with
  `ever(_auth.user, …)`; `Authorized` widgets and `can()` are reactive. The
  workspace, `TabsController` and `PatientSessionRegistry` are permanent GetX
  singletons keyed on patient id, with no dependency on the user at all.
- **Actor ids come from both sides.** 95 call sites read
  `authCtrl.user.value` when building a write (e.g. `recorded_by_id` on
  vitals). Because `user.value` flips atomically on switch, a form *submitted*
  after the switch is stamped with the new user on both the client and the
  server. See §6.4 for what that means for drafts.
- **Edge-function precedent** for anything needing the service-role key:
  `create-user-account` and `set-user-active` (`supabase/functions/`). Neither
  is anon-callable; the badge function has to be.
- **`pgcrypto` is enabled** (`20260822193000_enums.sql`), so `crypt()` and
  `gen_salt('bf')` are available for PIN hashing inside Postgres.
- **Printing precedent**: the paper-styled in-app dialogs in
  `printable_disposition_dialog.dart`. There is no QR library yet, and no
  camera dependency — `image_picker` is present but does not do live capture.
- **Idle behaviour**: none. A signed-in tablet stays signed in.

## 2. Design principles

- **Real session, real user.** The only thing that changes on switch is the
  Supabase session. Nothing else in the client is rebuilt.
- **Two factors, neither of which is the user id.** The badge QR holds an
  opaque random token (possession); the PIN is knowledge. The server stores
  a hash of each. A photographed badge alone is useless; a shoulder-surfed
  PIN alone is useless.
- **Server decides, client renders.** PIN verification, lockout, badge
  revocation and session minting all happen in one edge function. The
  Flutter side sends `{badgeToken, pin}` and receives either a session or a
  reason.
- **Fail fast, fail loud.** Wrong PIN, revoked badge, disabled account and
  lockout are distinct messages. Camera unavailable falls back to typing the
  badge number. Network down says so and leaves the previous user active.
- **Auditable.** Every switch, failed attempt, lock and badge issue/revoke is
  an `audit_events` row with the device id, readable with `view_audit_logs`.
- **Same conventions as the rest of the codebase.** Permission-gated RPCs in
  plpgsql, `history` → `audit_events` diversion, GetX controllers, a
  design doc per feature, tests in `test/`.

## 3. Threat model (what this protects and what it does not)

| Threat | Handled by |
|---|---|
| Lost or photographed badge | PIN required; badge revocable by admin, new token printed |
| PIN guessed | 5 failures → 15 min lockout per staff member, exponential after; audit |
| Departed staff | `is_active=false` already bans the auth user; badge function also checks it |
| Previous user's session lingering on the device | Edge function revokes the previous session server-side at switch |
| Tablet left unattended | Idle lock overlay (§6.5) after N minutes; hard sign-out after M minutes |
| Replayed API call with a captured badge token | Token hashed at rest; rate-limited per token and per device; TLS |
| Client-side impersonation | Impossible — RLS and RPCs use `auth.uid()` |

Out of scope: device theft with a live session inside the idle window, and
OS-level device security. Those are physical-control problems.

## 4. Domain model

### 4.1 `staff_credentials` — PIN, lockout state

One row per staff member, created lazily on first PIN set. Kept separate from
`profiles` so the `profiles_select` policy (any authenticated user may read
any profile) never exposes hashes or lockout state.

```sql
create table public.staff_credentials (
  user_id          uuid primary key references public.profiles(id) on delete cascade,
  pin_hash         text not null,                 -- crypt(pin, gen_salt('bf', 10))
  pin_set_at       timestamptz not null default now(),
  must_change_pin  boolean not null default false, -- admin-issued temporary PIN
  failed_attempts  int not null default 0,
  locked_until     timestamptz,
  last_success_at  timestamptz,
  updated_at       timestamptz not null default now()
);
alter table public.staff_credentials enable row level security;
-- No client policies at all: only SECURITY DEFINER functions and the
-- service-role edge function touch this table.
revoke all on public.staff_credentials from anon, authenticated;
```

PIN rules: 4–6 digits, not all-same, not a straight run. Enforced in
`set_my_pin` and mirrored client-side for instant feedback.

### 4.2 `staff_badges` — printed badges, revocable

A user can have more than one badge over time (reprints); only one is active.

```sql
create table public.staff_badges (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references public.profiles(id) on delete cascade,
  token_hash    text not null unique,      -- sha256(raw token); raw never stored
  badge_no      text not null unique,      -- short human code under the QR, e.g. 'B-0427'
  issued_by     uuid not null references public.profiles(id),
  issued_at     timestamptz not null default now(),
  revoked_at    timestamptz,
  revoked_by    uuid references public.profiles(id),
  revoke_reason text,
  label         text                       -- 'reprint 2026-09', optional
);
create unique index staff_badges_one_active
  on public.staff_badges (user_id) where revoked_at is null;
alter table public.staff_badges enable row level security;
create policy staff_badges_select on public.staff_badges
  for select using (public.has_permission('manage_users') or user_id = auth.uid());
-- Writes only through issue_badge / revoke_badge.
```

QR payload: `staff-badge:1:<badge_no>:<token>` where token is 32 random bytes,
base64url. The version prefix lets a future badge format coexist. `badge_no`
is what a person types when the camera is unavailable, and what appears in
the audit log; it is not a secret and is not sufficient on its own.

### 4.3 Server functions (plpgsql, SECURITY DEFINER)

| Function | Who | Does |
|---|---|---|
| `set_my_pin(p_current_pin text, p_new_pin text)` | any authenticated | Validates pattern; verifies current PIN if one exists; writes `pin_hash`; clears `must_change_pin`; audits `pin_set` |
| `admin_reset_pin(p_user_id uuid, p_temp_pin text)` | `manage_users` | Writes a temporary PIN with `must_change_pin=true`; audits |
| `issue_badge(p_user_id uuid, p_label text) returns (badge_no, token)` | `manage_users` | Revokes the current active badge, inserts a new row, **returns the raw token once** for printing; audits `badge_issued` |
| `revoke_badge(p_badge_id uuid, p_reason text)` | `manage_users` | Sets `revoked_at`; audits `badge_revoked` |
| `unlock_staff_pin(p_user_id uuid)` | `manage_users` | Zeroes `failed_attempts`, clears `locked_until`; audits |
| `my_credential_status() returns (has_pin, has_badge, badge_no, must_change_pin, locked_until)` | any authenticated | Drives the profile screen and first-run prompts without exposing hashes |

Token generation uses `gen_random_bytes(32)` from pgcrypto; the hash is
`encode(digest(token, 'sha256'), 'hex')`.

### 4.4 Edge function `badge-auth` (Deno, service role)

Anon-callable (`verify_jwt = false` in `config.toml`), because the tablet may
be sitting on the idle-lock screen with no live session. Two actions:

```
POST /badge-auth  { action: 'resolve', badgeToken }
  → 200 { badgeNo, name, role, roleName, photoUrl, initials, pinLength, mustChangePin }
  → 404 { error: 'badge_unknown' } | 410 { error: 'badge_revoked' } | 423 { error: 'account_disabled' }

POST /badge-auth  { action: 'authenticate', badgeToken, pin, deviceId, previousAccessToken? }
  → 200 { accessToken, refreshToken, expiresIn, user: {…profile} }
  → 401 { error: 'pin_incorrect', attemptsLeft }
  → 423 { error: 'locked', lockedUntil }
  → 428 { error: 'pin_not_set' }
```

`authenticate` steps, all with the service-role client:

1. Hash the badge token, find the active badge, join to profile; refuse if
   revoked or `is_active=false`.
2. Load `staff_credentials`; refuse if `locked_until > now()`.
3. `select crypt(pin, pin_hash) = pin_hash` (constant-time in pgcrypto). On
   failure: `failed_attempts += 1`; at 5 set `locked_until = now() + 15 min`,
   doubling per further block; audit `badge_auth_failed`; return `401`/`423`.
4. On success: reset counters, `last_success_at = now()`.
5. Mint a session: `auth.admin.generateLink({type:'magiclink', email})`
   yields `hashed_token`; an anon client calls
   `auth.verifyOtp({token_hash, type:'magiclink'})` and gets a full session.
   This is the supported way to obtain a session for a user without their
   password, and it does not touch the user's password or email settings.
6. If `previousAccessToken` was supplied, `auth.admin.signOut(previousAccessToken, 'local')`
   so the outgoing user's session is dead server-side, not just replaced on
   the device. Done *after* the new session is minted so a failure here
   never leaves the device with no session.
7. Audit `user_switched` with `{ from: previousUserId, to: userId, deviceId,
   badgeNo }`.

Rate limits inside the function: 10 `resolve` and 10 `authenticate` per
badge-token-hash per minute, 30 per `deviceId` per minute. Kept in a small
`badge_auth_attempts` table with a `pg_cron`-guarded daily prune, matching
how the notification sweeps are scheduled.

## 5. Session mechanics on the client

```
SwitchUserController.switchUser()
  ├─ state = scanning            (SwitchUserSheet opens full-screen, camera on)
  ├─ onScan(payload)             parse 'staff-badge:1:<no>:<token>'; invalid → shake, keep scanning
  ├─ state = resolving           badge-auth resolve  →  name/photo/role shown
  ├─ state = pin                 numeric pad, autofocus, submit on Nth digit
  ├─ state = authenticating      badge-auth authenticate (with previousAccessToken, deviceId)
  ├─ Supabase.auth.setSession(refreshToken)
  │     → onAuthStateChange(signedIn, newUser)
  │     → SupabaseAuthService loads profile → AuthController.user.value = new
  │     → realtime.setAuth(newToken): all open patient/encounter streams re-authorise in place
  │     → NotificationController rebinds; can()/Authorized re-evaluate
  ├─ state = done                sheet closes; snackbar "Now documenting as Nurse Barton"
  └─ (tabs, focused patient, encounter, drafts: untouched)
```

Nothing calls `signOut`, `Get.reset`, `Get.delete`, or `context.go`. The
router's redirect sees a non-null user throughout and leaves the location
alone.

Two guards on `AuthController`:

- `isSwitching` (RxBool). While true, `SupabaseAuthService`'s listener does
  not treat a transient null session as a logout, and the router redirect
  returns null. This covers the few milliseconds inside `setSession` and any
  `tokenRefreshed` echo.
- `switchUser` in `AuthController` skips `_applyTheme`. A shared device does
  not flip light/dark per person; the per-user theme preference remains for
  personal devices logging in the normal way.

Web is not a target for the ward tablet, but nothing here breaks it:
`setSession` and realtime re-auth behave the same on web.

## 6. Client design

### 6.1 Where "Switch User" lives

- The sidebar profile block (`workspace_shell.dart:_buildSidebarProfile`)
  gains a **Switch User** button beside the existing logout icon; the
  collapsed sidebar shows it as the avatar's tap action.
- Registered in the command palette as `Switch user` with shortcut
  **Ctrl/Cmd+Shift+U**.
- The idle lock overlay (§6.5) is the same sheet in "locked" mode.
- Logout stays where it is, for end of shift or leaving the ward. It is the
  only path that still closes the encounter.

### 6.2 `SwitchUserSheet`

Full-screen modal, tablet-first, dark background so the camera preview is
the only bright thing. Layout is one column that changes content by state:

1. **Scan**: `mobile_scanner` preview, a framing guide, "Scan your staff
   badge". Below it a small text button **Enter badge number**, which
   swaps the preview for a numeric field (`B-0427`) — for a broken camera or
   a glare-ruined badge. A hidden keyboard listener also accepts input from
   a USB/Bluetooth barcode gun (keyboard wedge, terminated by Enter), so a
   wall-mounted gun at the nurses' station works with no camera at all.
2. **Identity**: avatar (or initials), name, role. Large, so the person can
   confirm the badge resolved to *them*. Progresses to PIN automatically —
   there is no "Continue" button.
3. **PIN**: six dots, an on-screen 3×4 numeric pad (hardware keyboards also
   work), auto-submit when the entered length matches `pinLength` from
   `resolve`, so there is no submit tap. Wrong PIN shakes the dots, clears,
   shows "3 attempts left". Locked shows the unlock time and an "Ask an
   administrator" hint.
4. **Switching**: spinner for the sub-second `setSession`, then the sheet
   pops itself.

A **Cancel** affordance is present in states 1–3 and simply closes the sheet;
the previous user remains active. In locked mode (§6.5) there is no cancel.

Target timing on a mid-range Android tablet: scan-to-PIN-pad under 1 s,
PIN-to-active under 1.5 s. `resolve` and `authenticate` are the only network
round trips.

### 6.3 `SwitchUserController` (GetX, permanent)

Owns the state machine above, the `deviceId` (generated once, stored with
`shared_preferences`, shown in the audit log as e.g. `tablet-7f3a`), and the
idle timer. Injectable `BadgeAuthClient` so the state machine is unit-tested
against a fake that returns canned responses, exactly as `TabsController`
injects `navigate`.

`AuthService` grows members so the mock and Supabase implementations stay
symmetrical:

```dart
Future<UserProfile> adoptSession({required String accessToken, required String refreshToken});
Future<StaffCredentialStatus> myCredentialStatus();
Future<void> setMyPin({String? currentPin, required String newPin});
Future<IssuedBadge> issueBadge(String userId, {String? label});
Future<void> revokeBadge(String badgeId, String reason);
Future<String> adminResetPin(String userId);   // returns the temporary PIN once
Future<void> unlockStaffPin(String userId);
```

`MockAuthService.adoptSession` just switches `_currentUser` by uid, so every
existing widget test can exercise a switch without Supabase.

### 6.4 Drafts and unsaved work at the moment of switching

`FormDraftStore` keeps in-progress form input per patient chart. On switch:

- Drafts are **kept**. Losing a half-written note because a colleague needed
  the tablet for thirty seconds is worse than any attribution concern.
- The sheet's identity step shows a one-line notice when
  `PatientSessionRegistry.hasUnsavedDrafts(current)` is true: "Dr. Smith has
  unsaved changes on this chart. They will be saved under your name if you
  submit them." This is the right clinical semantics — whoever presses Save
  signs — and it is visible rather than silent.
- No attempt is made to auto-save the outgoing user's draft; an incomplete
  clinical entry must not be committed without its author pressing Save.

### 6.5 Idle lock

Two timers on `SwitchUserController`, reset by any pointer or key event
(a `Listener` around the shell body, the same place `CriticalAlertHost`
wraps):

| Timer | Default | Effect |
|---|---|---|
| Soft lock | 3 min | Overlay = `SwitchUserSheet` in locked mode. Session stays alive, streams stay open, the chart underneath stays exactly as it was. Any staff badge + PIN dismisses it — the *same* or a *different* person. Scanning a different person is just a switch. |
| Hard sign-out | 30 min | `logout()`. This is the one path that goes to `/login`, and it is deliberate: a tablet nobody has touched for half an hour should not hold a live clinical session. |

Both durations are `configureFacility` settings so a busy ER can lengthen
the soft lock. The overlay shows who is currently active ("Locked — Dr.
Smith"), so a person picking the tablet up knows whether they are about to
resume or switch.

### 6.6 Badge and PIN administration

**Admin, in `user_management_view.dart`** (behind `manage_users`):

- Each staff row shows a badge status chip: *No badge*, *B-0427*, or
  *Revoked*. Actions: **Issue badge** (opens the print dialog with the new
  QR), **Revoke badge** (reason required), **Reset PIN** (generates a
  temporary 6-digit PIN shown once; the user must change it on first use),
  **Unlock** when `locked_until` is set.
- **Print badges** for a filtered set of staff: an A4 sheet of 8 badges
  (54 × 86 mm, credit-card size) rendered by `qr_flutter`, in the same
  paper-styled dialog pattern as the discharge summary. Each badge carries
  the facility name, name, role, photo if present, the QR, and `badge_no` in
  clear text. The raw token exists only in that dialog's memory; closing it
  without printing means issuing again.

**Self-service, in `user_profile_view.dart`**:

- A **PIN** section: set or change PIN (current PIN required to change,
  unless `must_change_pin`). On first login after an admin reset, the app
  routes to this section before anything else, the same way a
  password-expired flow would.
- Shows the user's own badge number and issue date so they can tell an
  admin which one to revoke.

### 6.7 Dependencies

| Package | Why | Platforms |
|---|---|---|
| `mobile_scanner` | live camera QR decode | Android, iOS, macOS, web |
| `qr_flutter` | render badge QR for printing | all (pure Dart) |
| `shared_preferences` | persist `deviceId` and timer settings | all |

Android needs `CAMERA` in `AndroidManifest.xml`; iOS needs
`NSCameraUsageDescription` in `Info.plist`. Both are absent today.

## 7. Phases

Each phase is independently deployable and committed to `main` on its own,
following the pharmacy portal's cadence.

### Phase 0 — Credentials and badges (server only)

- Migration `…_staff_credentials_and_badges.sql`: §4.1, §4.2, the six
  functions in §4.3, `badge_auth_attempts`, audit diversion, grants.
- `AuthService` additions (§6.3) with mock + Supabase implementations.
- Tests: PIN pattern validation (Dart mirror of the SQL rules);
  `MockAuthService` credential state round-trips.
- Deploy migration. Nothing user-visible yet.

### Phase 1 — Badge issue, print, PIN self-service

- Admin actions and badge chips in `user_management_view.dart`.
- `PrintableBadgeSheetDialog` with `qr_flutter`.
- PIN section in `user_profile_view.dart`, `must_change_pin` first-run route.
- Tests: badge payload encode/decode; admin actions hidden without
  `manage_users`; PIN form validation.
- Outcome: badges can be printed and staff can set PINs, before any tablet
  relies on them.

### Phase 2 — `badge-auth` edge function

- `supabase/functions/badge-auth/index.ts`, `verify_jwt = false`, both
  actions, lockout, rate limit, session minting, previous-session revocation,
  audit.
- Deno tests against a local Supabase for: unknown badge, revoked badge,
  disabled account, wrong PIN ×5 → locked, success returns a session whose
  `auth.uid()` is the badge owner, previous session revoked.
- Deploy function. Still nothing in the UI calls it.

### Phase 3 — Switch User in the app

- `SwitchUserController`, `BadgeAuthClient` (+ fake), `SwitchUserSheet` with
  scan / manual entry / keyboard-wedge input, identity, PIN states.
- `AuthController.switchUser` + `isSwitching` guard; router redirect respects
  it; `SupabaseAuthService.adoptSession`.
- Sidebar button, command palette entry, shortcut.
- Draft notice (§6.4).
- Tests: state machine transitions on each server response; a widget test
  that opens a patient tab, switches user via the mock, and asserts the
  same tab, patient and drafts are still there and `user.value` changed;
  `Authorized` re-evaluates after switch (nurse → doctor reveals
  "Prescribe").
- Manual check on a real tablet: open an encounter, switch three times,
  confirm streams keep updating (add a vital from another device mid-way)
  and that `audit_events` shows `user_switched` with the device id.

### Phase 4 — Idle lock and hard sign-out

- Activity `Listener` in the shell, soft-lock overlay, hard sign-out timer,
  facility settings for both durations.
- Tests: fake clock drives the timers; overlay appears and is dismissed by a
  mock switch; hard timer calls `logout`.

### Phase 5 — Hardening and go-live

- Audit log view filters for `user_switched` / `badge_auth_failed`.
- Badge reprint flow; bulk-issue for all staff without a badge.
- Runbook in this document: printing badges, resetting a PIN, what to do
  when a badge is lost.
- Pre-launch: every active staff member has a badge and a PIN; the ward
  tablets have the camera permission granted; `pg_cron` status confirmed for
  the attempts prune (same caveat as the pharmacy sweeps).

## 8. Decisions taken in this proposal (challenge before Phase 0)

1. **Session swap via magic-link token exchange, not a custom JWT.** Custom
   JWTs would need the project's JWT secret in the edge function and
   bypass GoTrue's session table, so `set-user-active` could not revoke
   them. `generateLink` + `verifyOtp` produces ordinary sessions that every
   existing mechanism understands.
2. **Previous session revoked server-side, never `signOut` on the client.**
   The client-side `signOut` is what destroys the workspace.
3. **Soft lock keeps the session alive.** A locked tablet is protected by
   the overlay only, for at most the hard-sign-out window. Signing out on
   soft lock would close every stream and force a chart reload on every
   unlock, which defeats the purpose. If the ward decides the overlay is not
   enough, shorten the hard timer rather than changing the mechanism.
4. **Badge number is printed in clear text.** It is an index, not a secret,
   and it is what makes the no-camera fallback and the audit log usable.
5. **PIN is per person, not per device.** A device PIN would make every
   entry attributable only to "the tablet".
6. **Drafts survive a switch and are signed by whoever submits.** See §6.4.
7. **No offline switching.** Without the server there is no way to verify
   the PIN or mint a session. The sheet says "No connection — Dr. Smith
   remains signed in" and the previous user continues.

## 9. Open questions for the ward

- PIN length: fixed 4, fixed 6, or 4–6? The proposal says 4–6 with
  auto-submit at the stored length; a fixed length is simpler to explain.
- Soft-lock default: 3 minutes is a guess. The ER may want 5, the pharmacy 1.
- Should a doctor be able to *witness* (countersign) on the same tablet by
  scanning their badge inside a dialog without switching the active user?
  The controlled-drug register already picks a witness from a list; a badge
  scan would be a stronger witness proof. Not in scope here, but the
  `resolve` action is designed to make it a small follow-up.

## 10. As built

### 10.1 Where the build differs from the proposal

- **Typed badge numbers need a backup code.** A printed badge number alone
  would drop the "something you have" factor, because anyone can read it off
  a colleague's card. Each badge therefore also carries an 8-character backup
  code from an alphabet without 0/O/1/I/L, stored as a sha256 hash
  (`staff_badges.manual_code_hash`). Manual entry is badge number plus backup
  code, then PIN. Case, spaces and dashes are ignored on both.
- **Idle settings are per device, not facility-wide.** Whether a tablet is
  shared, and how quickly it locks, depends on where it lives. They are stored
  on the device (`DeviceSettings`, shared_preferences) and edited from the
  Settings screen's *Shared Ward Device* card. Idle lock and hard sign-out run
  only on a device marked as shared; a personal workstation never locks itself.
  Lock choices are never to 10 min (default 3); sign-out 15 min to 4 h
  (default 30).
- **No scheduled job.** The rate-limit ledger (`badge_auth_attempts`) prunes
  itself: about one call in a hundred deletes rows older than a day. Nothing
  depends on `pg_cron`.
- **The login screen has a badge option.** After a hard sign-out the next
  person signs in with badge and PIN rather than email and password.
- **The lock sits above every route and dialog.** `SharedDeviceHost` wraps the
  router's Navigator via `GetMaterialApp.router(builder:)`. It counts taps and
  key presses anywhere as activity, including inside dialogs. It draws the lock
  over open dialogs too, blocks touches and screen readers underneath, and
  takes keyboard focus, so typing cannot reach a form under the lock.
- **Temporary PINs prompt for a new one** after any sign-in with one, whether
  the person used their badge or their password.
- **Printing renders the cards, then embeds them as images.** The PDF standard
  fonts cannot draw Arabic, Amharic and many other scripts a name may be
  written in, while Flutter can. Each card is rendered at about 300 dpi and
  placed on an A4 sheet, 8 cards per page.
- **Same-person unlock is audited separately** as `badge_unlock`. A switch
  between people is `user_switched`, and a badge sign-in from the login screen
  is `badge_sign_in`.

### 10.2 Pieces

| Layer | Where |
|---|---|
| Tables, functions, grants | `supabase/migrations/20260912500000_staff_badges_and_pins.sql` |
| Session minting | `supabase/functions/badge-auth/index.ts` (`verify_jwt = false` in `config.toml`) |
| Value types, PIN rules | `lib/data/models/staff_credentials.dart` |
| Edge-function client | `lib/data/services/badge_auth_client.dart` |
| Session swap in place | `SupabaseAuthService.adoptSession`, `AuthController.adoptBadgeSession` |
| Flow and idle timers | `lib/ui/features/auth/controllers/switch_user_controller.dart` |
| Scan / code / PIN panel | `lib/ui/features/auth/widgets/switch_user_panel.dart` |
| Lock layer | `lib/ui/features/auth/widgets/shared_device_host.dart` |
| PIN self-service | profile screen, `badge_sign_in_card.dart`, `change_pin_dialog.dart` |
| Badge administration | staff directory: *Badge & PIN* column, per-row menu, *Issue Missing Badges*; `badge_print_dialog.dart` |
| Entry points | sidebar button, command palette (*Switch User*, *Lock This Device*), Cmd/Ctrl+Shift+U, login screen |

### 10.3 Tests

- `test/staff_credentials_test.dart` covers the PIN rules, badge payloads,
  typed-code normalisation and error mapping.
- `test/badge_credentials_mock_test.dart` checks that the offline service fails
  the same ways the database does.
- `test/switch_user_test.dart` covers the whole flow. It checks that a switch
  never passes through signed-out and hands the old session over for
  revocation. It checks that tabs, routes and open charts are untouched, and
  that permission-gated UI follows the new person. It also covers the idle lock
  and hard sign-out on a fake clock, the lock layer blocking the app, and
  keyboard-wedge readers.
- `test/badge_admin_test.dart` covers issue, reissue, revoke, temporary PIN
  and bulk issue from the directory, plus the badge card and PDF sheet.
- `tool/badge_auth/test_badges_sql.py` and `tool/badge_auth/test_badge_fn.py`
  run against a local stack (`supabase start`, then
  `supabase functions serve badge-auth`). They exercise the migration and the
  edge function for real. The checks cover:
  - privileges;
  - bcrypt storage;
  - lockout, and lockout doubling;
  - rate limits;
  - reissue and revoke;
  - disabled accounts;
  - the audit trail;
  - that a minted session works under RLS;
  - that the outgoing session is revoked on the server.

### 10.4 Deploying

The backend is the local Supabase stack (the hosted project was retired on
2026-10-06). Its edge runtime serves `badge-auth` straight from
`supabase/functions/`, with `verify_jwt = false` set in `supabase/config.toml`,
so there is no deploy step: a change to the function is live on the next
request, and a config change on the next `supabase stop && supabase start`.
Migrations go in with `supabase migration up --local`.

The mobile builds need the camera permission, which is already declared for
Android, iOS and macOS. On the tablet itself, open Settings and switch on
*This is a shared device*.

### 10.5 Runbook

- **Before go-live:** in the staff directory, use *Issue Missing Badges* and
  print the sheet. Each person signs in once with their password and sets a
  PIN from their profile.
- **Lost badge:** open the person's *Badge & PIN* menu and choose *Revoke
  badge*, with a reason. Then choose *Issue and print badge*. The old card
  stops working at once.
- **Forgotten PIN:** choose *Issue temporary PIN* and hand it over in person.
  They sign in with it and are asked to choose their own.
- **Locked badge:** it unlocks by itself after 15 minutes, doubling with each
  further lockout up to a day. To clear it sooner, choose *Unlock PIN*.
- **Who used the tablet:** the audit log's *Badges & PINs* entries record every
  switch, failed PIN and lockout, with the device name.

### 10.6 Known limitations

- Switching needs the server. Offline, the current person stays signed in and
  the panel says so.
- The Android back button is ignored while the device is locked
  (`LockAwareBackButtonDispatcher`), so the page under the lock cannot change.
