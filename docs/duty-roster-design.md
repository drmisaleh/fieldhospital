# Duty Roster

`Shift → Department → Duty Role → Staff`, with departments and duty roles as
rows rather than columns. Adding an ICU, renaming a position or changing what a
ward normally staffs is data entry, not a migration.

## Why these tables and not the obvious ones

Two names in the schema look like duplication until you know what the codebase
already had.

**`departments` is new.** There was no department entity. `wards`,
`operation_theaters` and `outpatient_clinics` are three separate master-data
tables, and ER/OPD exist only as portal permissions. Unifying them would mean
migrating three tables that `patients`, `encounters` and `actions` already
reference, so instead `departments` carries an optional soft link
(`unit_type` / `unit_id`) back to the facility unit it stands for, and the
migration seeds it from those tables. On a fresh install, where those tables are
still empty, fallback rows give the hospital a theatre and a ward to roster.

**`duty_roles` is not `public.roles`.** `public.roles` is the RBAC table —
`doctor`, `nurse`, with permission arrays driving `has_permission()`. A duty
role (`Scrub Nurse`, `Team Leader`) is a position on a shift, not a set of
capabilities: one nurse account fills Scrub Nurse today and Circulating Nurse
tomorrow with identical permissions throughout. Conflating them would mean a
permission change every time the roster changes.
`duty_roles.eligible_role_ids` references `public.roles(id)`, so eligibility
filtering reuses the existing staff structure instead of duplicating it.

## Schema

| Table | Holds |
|---|---|
| `departments` | Staffable units, optionally linked to a ward/OT/clinic |
| `shift_types` | Named duty periods — configurable, because "three shifts" is an assumption |
| `duty_roles` | Positions on a shift, with RBAC eligibility |
| `department_roles` | The **template**: what a department normally staffs |
| `shifts` | A duty period with a lifecycle |
| `shift_departments` | Which departments a shift covers |
| `shift_assignments` | One slot: role × department × shift, and who fills it |
| `shift_assignment_history` | Recorded staff changes on published rosters |

Decisions worth knowing:

- **`shifts.ends_at` is stored, not derived.** A night shift crosses midnight,
  so every "who is on duty now" query is a plain range test rather than case
  logic repeated in SQL and Dart.
- **`shift_assignments.shift_id` is denormalised** and maintained by a trigger.
  Supabase realtime streams filter one column on the base table and cannot join;
  without it the roster screen would subscribe to every assignment in the
  hospital and filter client-side.
- **`staff_role_snapshot`** freezes the RBAC role at assignment time. Roles are
  mutable rows, so a roster from last month would otherwise be re-rendered — and
  re-judged for eligibility — by whatever role the person holds today.
- **A vacant slot is a row with a null `staff_id`.** That is what an unfilled
  required role looks like, and what the pre-publish summary reports on. A role
  that allows several staff is several rows.
- **Departments and duty roles are archived, never deleted.** The foreign keys
  from `shift_departments` and `shift_assignments` are `on delete restrict` so
  historical rosters stay readable.

## Permissions

| Permission | Grants |
|---|---|
| *(none)* | Reading the roster — every signed-in user must be able to see who is on duty |
| `manage_roster` | Create and edit shifts, departments and assignments |
| `publish_roster` | Move a roster out of draft |
| `configure_roster` | Maintain departments, duty roles and templates |

`publish_roster` is separate on purpose: a ward clerk may draft the roster that
only a matron publishes. The split is enforced by a database trigger, not just
hidden in the UI — a nurse attempting the status change is refused with `42501`.

## Audit trail

Staff changes on a **published** roster are written to
`shift_assignment_history` by a `SECURITY DEFINER` trigger. That table has no
insert, update or delete policy, so the trigger is its only writer and a client
can neither forge nor erase an entry — the same design as `public.audit_events`.

Draft rosters are deliberately not audited. A roster being built churns through
dozens of picks, and logging each one would bury the changes that matter: the
ones made after staff started relying on the published roster.

The reason for a change rides along in a write-only `change_reason` column,
which the trigger copies into the history row and blanks. A plain `UPDATE`
cannot otherwise carry one.

## Conflict detection

`roster_staff_conflicts()` returns overlapping duty for one person. It is a
query, not a constraint: in a field hospital one surgeon legitimately covers two
departments in a single shift, so an overlap is surfaced, an explicit reason is
asked for, and `conflict_override` records that a supervisor accepted it.

Same-shift clashes — one person in two departments of the roster being edited —
are derived in `RosterBoard` without a round trip. Everything else the
validation reports (unfilled required roles, ineligible staff, duplicate
departments, inverted windows) is computed in one place so the editor banner,
the publish dialog and any future caller agree.

Genuinely invalid states are refused by the database rather than validated
client-side: a unique index stops the same person holding one duty role twice in
a department, and another stops a department appearing twice on one shift.

## Where the code lives

- `supabase/migrations/20260908090000_duty_roster.sql`
- `lib/data/models/roster_models.dart` — entities
- `lib/data/models/roster_board.dart` — assembly and validation
- `lib/data/repositories/roster_repository.dart` — template expansion, copy
- `lib/ui/features/roster/` — controller, screens, dialogs
- `test/duty_roster_test.dart`

## Not built

On-call and weekend duty, leave integration, automatic generation, notifications,
attendance verification and minimum-staffing rules are all reachable from this
shape without a schema redesign, and none are implemented.
