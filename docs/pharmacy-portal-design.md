# Pharmacy Portal — Design & Plan

Status: proposal, 2026-09-11. Nothing in this document is implemented yet.

Companion documents: `fluid-therapy-design.md` (the medication section this
portal sits on top of), `duty-roster-design.md` (the master-data and
permission conventions this follows).

## Goal

Give the pharmacist a workplace of their own, the way the lab technician has
`/lab-portal` and the radiographer has `/radiology-portal`, and connect it to
the medication system so that:

- every new or changed prescription reaches the pharmacy without anyone
  walking to the dispensary;
- the pharmacist can clinically verify an order and the ward sees the result
  on the medication chart;
- dispensing is recorded against the order, so the ward knows what supply it
  has and the pharmacy knows what left the shelf;
- stock on hand, batches and expiries are tracked, and the pharmacy is
  warned before a drug runs out or expires.

## 1. Where the code is today

What exists and is reusable:

- **Prescribing and the MAR** are complete: `medication_orders`,
  `medication_occurrences`, `medication_administration`,
  `medication_order_actions`, with one-transaction server functions
  (`modify_medication_order_atomic`, `record_infusion_event`,
  `sweep_medication_doses`). Lifecycle is `draft → active → onHold →
  discontinued/completed/cancelled`.
- **The pharmacist role** exists in `public.roles` with
  `dispense_medication`, `administer_medication` and
  `access_inpatient_portal`. The permission `dispense_medication` is declared
  in `app_permissions.dart` but nothing checks it; the RBAC migration says so
  in a comment: "no dispensing table exists in the schema yet".
- **Portal precedent**: `RadiologyPortalTab` in
  `lib/ui/features/dashboard/views/radiology_portal_view.dart`, routed at
  `AppRoutes.RADIOLOGY_PORTAL`, gated by `access_radiology_portal`, fed by a
  stream of `actions` rows and notified by the
  `notify_on_action_lifecycle` trigger.
- **Master-data precedent**: `fluid_products` (read by everyone, written with
  `configure_facility`, `history` jsonb for audit, `FluidFormularyPanel` on
  the dashboard).
- **Plumbing**: `has_permission()`, `users_with_permission()`,
  `notify_users()`, `audit_events`, a guarded `pg_cron` schedule.

What is missing, and what the plan has to build:

1. **There is no drug catalogue.** The prescribing form writes
   `medicationId: medName` (free text). A pharmacy cannot verify, dispense or
   count stock against a free-text string, so a formulary comes first.
2. **No pharmacy state on the order.** Nothing records that a pharmacist has
   looked at an order or what has been supplied against it.
3. **No dispensing or stock tables.**
4. **No pharmacy notifications.** The notification trigger only watches
   `actions` (lab and radiology); medication orders live in their own table.
5. **No portal, route or permission** for the pharmacy.

## 2. Design principles

- **Same shape as the other portals.** A tab under the dashboard, a route,
  an `access_*` permission, a stream-fed work queue, and notifications from a
  database trigger. Pharmacists already know how the lab portal behaves.
- **The order stays the source of truth.** Pharmacy state (verification,
  supply) is recorded *against* `medication_orders`, never copied into a
  second order table. The ward MAR reads it from the same row it already
  streams.
- **Server functions for every write that touches two tables.** Verify,
  dispense and stock movements are plpgsql RPCs that check the permission,
  write the event, update the order or the stock row, and log to
  `medication_order_actions` or `audit_events` in one transaction. This is
  how the fluid work was built and it keeps the Flutter side thin.
- **Soft gates, not hard stops.** A field hospital cannot wait for a
  pharmacist at 03:00. An unverified order is administrable; the MAR shows a
  badge, and the administration record notes it. Stat orders never wait.
- **Free text survives.** Old orders and drugs not in the formulary still
  work. The formulary link is a nullable FK beside the existing text columns.
- **Master data is editable in the app** (with `configure_facility`), seeded
  from a CSV so the ICRC standard catalogue can be imported.

## 3. Domain model

### 3.1 `drug_products` — the formulary (Phase 0)

Mirrors `fluid_products`.

As built (`20260911234000_drug_products.sql`):

```sql
create table public.drug_products (
  id               uuid primary key default gen_random_uuid(),
  code             text,                  -- catalogue or supplier item code, optional
  generic_name     text not null,
  brand_name       text,
  form             text not null,         -- tablet, capsule, oralLiquid, injection, infusion, ...
  strength         text not null,         -- as printed: '500 mg', '40 mg/mL (2 mL)'
  dose_unit        text not null,         -- the unit a dose is prescribed in (the form's list)
  routes           text[] not null,       -- allowed routes; the first is the default
  dispensing_unit  text not null,         -- tablet, vial, ampoule, bottle
  pack_size        int,
  is_controlled    boolean not null default false,
  is_high_alert    boolean not null default false,
  storage          text,                  -- room, fridge, frozen, locked
  max_daily_dose   numeric,               -- in dose_unit; prefills a PRN ceiling
  is_active        boolean not null default true,
  sort_order       int not null default 0,
  created_at       timestamptz not null default now(),
  history          jsonb not null default '[]'::jsonb
);
-- unique on (lower(trim(generic_name)), form, lower(trim(strength)))
```

Changes from the first draft of this section: `route_default` and
`routes_allowed` became one ordered `routes` array; `max_dose_per_24h` and
`max_dose_unit` became `max_daily_dose`, always in `dose_unit`, because the
form's PRN ceiling is in the order's dose unit; `strength_value` and
`strength_unit` were dropped until a phase needs to compute with them (stock
conversion in Phase 4). `dose_unit` and `routes` are checked against the
form's own lists (`DrugFormulary.doseUnits`, `DrugFormulary.routes`).

RLS: select for any active user, write with `configure_facility`.

`medication_orders` gains `drug_product_id uuid references drug_products`.
The prescribing form offers an autocomplete over the formulary; picking a
product fills name, form, strength, default route and the 24-hour ceiling.
Typing something not in the list still works and leaves the FK null. A
`therapy_category` of `ivFluid`/`bloodProduct` keeps using `fluid_products`.

### 3.2 Pharmacy verification, on `medication_orders` (Phase 2)

```sql
alter table public.medication_orders
  add column verification_status text not null default 'pending'
    check (verification_status in ('pending','verified','queried','notRequired')),
  add column verified_by         text,
  add column verified_by_id      uuid,
  add column verified_at         timestamptz,
  add column verification_note   text;
```

Rules:

- New orders start `pending`; stat orders and orders prescribed by a
  pharmacist start `notRequired`.
- `modify_medication_order_atomic` resets the successor order to `pending`
  (a regimen change is a new order row, so this is already the natural
  outcome; the function only needs to not copy the columns).
- `queried` means the pharmacist has a question. The prescriber is notified;
  the order stays administrable with a badge.
- `medication_order_action_type` gains `verify` and `query`. Every
  verification writes a `medication_order_actions` row, so the order's
  existing action log shows the pharmacy step in sequence with START/HOLD.

RPC `verify_medication_order(p_order_id, p_status, p_note)`: requires
`verify_medication_order`, refuses on non-active orders, writes the columns
and the action row, and notifies the prescriber when the status is `queried`.

### 3.3 Dispensing (Phase 3)

```sql
create table public.dispense_events (
  id                  uuid primary key default gen_random_uuid(),
  medication_order_id uuid not null references medication_orders,
  patient_id          uuid not null references patients,
  encounter_id        uuid not null references encounters,
  drug_product_id     uuid references drug_products,
  stock_item_id       uuid references stock_items,    -- Phase 4, nullable until then
  kind                text not null check (kind in ('initial','refill','return','takeHome')),
  quantity            numeric not null check (quantity > 0),
  unit                text not null,
  batch_number        text,
  expiry_date         date,
  dispensed_by        text not null,
  dispensed_by_id     uuid,
  dispensed_at        timestamptz not null default now(),
  received_by         text,                          -- ward nurse who signed
  notes               text
);
```

`medication_orders` gains a derived `supply` jsonb maintained by the dispense
RPC: `{quantityOnWard, unit, lastDispensedAt, estimatedRunOutAt}`.
`estimatedRunOutAt` comes from the order's schedule (doses per day × dose) so
the pharmacy queue can sort by "runs out soonest".

RPC `dispense_medication_order(...)`: requires `dispense_medication`, inserts
the event, updates `supply`, decrements stock when a `stock_item_id` is given
(Phase 4), and logs a `dispense` action. A `return` kind increments supply
back and, in Phase 4, restocks.

Discontinuing an order that still has supply on the ward notifies the
pharmacy so the stock comes back.

### 3.4 Stock (Phase 4)

```sql
create table public.stock_items (
  id               uuid primary key default gen_random_uuid(),
  drug_product_id  uuid not null references drug_products,
  location         text not null default 'pharmacy',   -- pharmacy, ward stock, OT, ER
  batch_number     text not null,
  expiry_date      date not null,
  quantity_on_hand numeric not null default 0 check (quantity_on_hand >= 0),
  unit             text not null,
  reorder_level    numeric,
  unique (drug_product_id, location, batch_number)
);

create table public.stock_movements (
  id             uuid primary key default gen_random_uuid(),
  stock_item_id  uuid not null references stock_items,
  kind           text not null check (kind in
                   ('receipt','dispense','return','transfer','adjustment','expired','damaged')),
  quantity       numeric not null,                    -- signed
  reference_id   uuid,                                -- dispense_event, transfer pair, etc.
  performed_by   text not null,
  performed_by_id uuid,
  performed_at   timestamptz not null default now(),
  reason         text
);
```

A trigger on `stock_movements` maintains `quantity_on_hand`; the check
constraint refuses a movement that would go negative, which is the whole
integrity story. RPCs: `receive_stock`, `adjust_stock`, `transfer_stock`.

Controlled drugs (`is_controlled`) require a witness on every movement
(`witness_id`, enforced by the RPC) and appear in a separate register view
with a running balance, which is what an inspection asks for.

### 3.5 Notifications

A new trigger `notify_on_medication_order_lifecycle` on `medication_orders`
mirrors `notify_on_action_lifecycle`:

| Event | Recipients | Category | Route |
|---|---|---|---|
| Order inserted (active, not notRequired) | `users_with_permission('verify_medication_order')` | `pharmacy_order` | `/pharmacy-portal` |
| Order queried | prescriber | `pharmacy_query` | encounter medication tab |
| Order discontinued with supply on ward | `dispense_medication` holders | `pharmacy_return` | `/pharmacy-portal` |

A guarded `pg_cron` sweep (same pattern as the dose sweep) raises
`pharmacy_low_stock` when `quantity_on_hand <= reorder_level` and
`pharmacy_expiry` for batches expiring within 90 days, deduped per item per
week. In Phase 3 the same sweep raises `pharmacy_resupply` when an active
order's `estimatedRunOutAt` is within 24 hours.

### 3.6 Permissions and role

Add to `app_permissions.dart` and the roles migration:

- `access_pharmacy_portal` — see the portal.
- `verify_medication_order` — clinical verification.
- `manage_stock` — receipts, adjustments, transfers.
- `dispense_medication` — already exists, now enforced.

Pharmacist role becomes `access_pharmacy_portal, verify_medication_order,
dispense_medication, manage_stock, administer_medication,
access_inpatient_portal`. Doctors get nothing new; nurses get nothing new
(ward-stock transfers are done from the portal by pharmacy staff).

## 4. The portal

`lib/ui/features/pharmacy/`, routed at `AppRoutes.PHARMACY_PORTAL =
'/pharmacy-portal'`, `DashboardView.pharmacyPortal()` like the radiology one.

Tabs:

1. **Queue** — active orders across all encounters, one card per order
   with patient, ward, drug, dose, route, frequency, priority, verification
   badge, supply badge. Filters: needs verification / needs supply / queried
   / all. Sorted stat first, then by run-out time. Card actions: Verify,
   Query, Dispense, open the encounter's medication tab (existing deep link).
2. **Dispensing log** — `dispense_events` for the day, printable, grouped by
   ward. This is the hand-over sheet.
3. **Stock** (Phase 4) — by product: on hand, batches, expiries, reorder
   level; receive/adjust/transfer dialogs; controlled-drug register.
4. **Formulary** — the `drug_products` editor, reusing the
   `FluidFormularyPanel` and `master_data_audit_dialog` patterns.

Controller: `PharmacyController` (GetX), streaming
`medication_orders` where `status in ('active','onHold')` joined with the
patient's current ward from `encounters`, plus `dispense_events` and
`stock_items`. It does not duplicate `MedicationController`; the verify and
dispense RPCs are exposed on `DatabaseService` and used by both.

## 5. Ward-side changes (the integration)

- `MedicationOrder` model: `drugProductId`, `verificationStatus`,
  `verifiedBy`, `verifiedAt`, `verificationNote`, `supply`.
- `medication_chart_widget.dart`: a small badge per order row —
  "Unverified", "Queried: <note>", "Verified ✓", "Supply: 12 tabs, runs out
  Thu". Nothing blocks; the badge is the gate.
- `recordAdministration` stamps `metadata.verificationStatusAtAdmin` on the
  administration so the audit trail shows a dose was given before
  verification.
- `unified_medication_form_dialog.dart`: formulary autocomplete; controlled
  and high-alert products show a banner; the 24-hour ceiling prefills.
- Disposition/discharge: the discharge plan gets a "take-home medications"
  step that produces `takeHome` dispense events from the active orders. This
  is the last phase, once the rest is stable.

## 6. Migrations

One per phase, in the existing naming style:

| Migration | Contents |
|---|---|
| `drug_products.sql` | table, RLS, seed from CSV, `medication_orders.drug_product_id` |
| `pharmacy_portal.sql` | permissions, role update, `notify_on_medication_order_lifecycle` |
| `medication_verification.sql` | columns, enum values, `verify_medication_order` RPC |
| `dispensing.sql` | `dispense_events`, `supply` column, `dispense_medication_order` RPC, discontinue notification |
| `stock.sql` | `stock_items`, `stock_movements`, trigger, RPCs, controlled-drug witness, cron sweep |

Every RPC follows the house rules: `security definer`, `set search_path =
public`, permission checked with `has_permission()`, status precondition
checked and raised as an error the Flutter side already maps.

## 7. Phasing

Each phase ships on its own and is useful on its own.

| Phase | Deliverable | Depends on |
|---|---|---|
| 0 | Formulary table, seed, prescribing autocomplete | — |
| 1 | Portal shell: permission, route, queue tab (read-only), order notification | 0 |
| 2 | Verification: RPC, action log, MAR badge, query notification | 1 |
| 3 | Dispensing: events, supply on the order, dispensing log tab, resupply/return notifications | 2 |
| 4 | Stock: items, movements, receipts, expiry and low-stock sweep, controlled-drug register | 3 |
| 5 | Discharge take-home dispensing, consumption reports | 3 |

### Phase 0 status: implemented 2026-09-11 (not yet committed or deployed)

- Migration `20260911234000_drug_products.sql`: `drug_products` with RLS,
  the audit-history trigger and realtime; `medication_orders.drug_product_id`
  (nullable FK, partial index); a 48-product starter seed drawn from the WHO
  essential medicines list and common field-surgery stock. **The seed needs
  a pharmacist's review against local stock before go-live**, particularly
  the controlled and high-alert flags and the two daily maximums
  (paracetamol 4 g).
- Model `lib/data/models/drug_product.dart`: `DrugProduct`, `DrugForm`,
  `DrugStorage`, and `DrugFormulary` (search ranking, `byId`, the shared
  route and dose-unit lists).
- `MedicationOrder.drugProductId`, written only when set, so the app can
  ship before the migration without breaking inserts.
- Services: `getDrugProductsStream`, `addDrugProduct`, `updateDrugProduct`
  on the abstract, Supabase, mock and delegating services; the repository
  and `PatientController` (`drugProducts`, add, update, archive/reactivate
  with audit reasons).
- Settings: `DrugFormularyPanel` under the fluid formulary, with filter,
  archived toggle, and an add/edit dialog.
- Prescribing: the medication name field searches the formulary as it is
  typed. Picking a product sets the name to its label, the dose unit, the
  default route and the PRN ceiling, and links the order. Controlled and
  high-alert products say so under the field. Typing a different name, or
  tapping a preset chip, unlinks it; a drug not in the formulary is still
  prescribed by name and is marked "Not in the formulary".
- Tests: `test/drug_formulary_test.dart` (24 tests). Full suite passes;
  analyzer issue count unchanged.
- Not done in Phase 0: backfilling `drug_product_id` on existing orders, and
  the preset chips still prescribe by name rather than resolving to a
  product.

### Phase 1 status: implemented 2026-09-12 (not yet committed or deployed)

- Migration `20260912000000_pharmacy_portal.sql`: grants
  `access_pharmacy_portal` to `pharmacist` and `admin` (idempotent; a
  notice, not a failure, if no other role holds it, since `pharmacist` is
  not a system role); trigger `medication_orders_notify_pharmacy` sends a
  `pharmacy_order` notification when an order goes live (inserted active or
  on hold, or moved out of draft by a plan commit), titled "New
  prescription" or, for a regimen change, "Changed prescription". Stat,
  urgent, emergency and one-time orders are `warning`; blood products are
  skipped.
- Recipients are `access_pharmacy_portal` holders for now; §3.5's
  `verify_medication_order` arrives with Phase 2 and the trigger moves to it
  then.
- Portal: `/pharmacy-portal` (`PharmacyPortalTab`), gated in the router, in
  the sidebar, the dashboard tab switch and the command palette. The queue
  (`lib/data/models/pharmacy_queue.dart`) shows every active and on-hold
  order except blood products: emergency, then STAT and one-time doses,
  then urgent, then routine, newest first within each. Cards show the drug,
  regimen, patient, ward and bed, time ordered and indication, with badges
  for priority, on hold, changed, controlled, high alert and not in
  formulary. Filters: all, urgent, not in formulary, controlled and high
  alert; search by drug, patient, ward or visit ID. "Open chart" goes to the
  encounter's medication tab.
- Data: `getActiveMedicationOrdersStream` on every database service. The
  Supabase version streams `medication_orders` and filters by status in the
  app, because a realtime `in` filter would never deliver an order's move to
  discontinued. Streaming the whole table matches how encounters and vitals
  are streamed today; a server-side view is the fix if it grows too large.
- Tests: `test/pharmacy_portal_test.dart` (9 tests).

### Phase 2 status: implemented 2026-09-12 (not yet committed or deployed)

- Migration `20260912100000_medication_verification.sql`:
  - `verify_medication_order` permission for `pharmacist` and `admin`; the
    new-prescription notification now goes to its holders.
  - `medication_orders` gains `verification_status`, `verified_by`,
    `verified_by_id`, `verified_at`, `verification_note` and
    `prescribed_by_id`. Existing rows are `notRequired`. The prescriber is
    backfilled from each order's earliest action, because the prescriber
    columns were dropped in 20260823230000 and a query needs a recipient.
  - `medication_orders_before_insert` stamps the prescriber (`auth.uid()`)
    and the starting status: `notRequired` for stat, emergency and
    one-time orders, blood products, and orders written by someone whose
    role verifies orders; `pending` otherwise. A regimen change is a new
    row, so it is checked again.
  - `medication_orders_guard_verification` keeps these columns unchanged on
    any update not made by the RPC, so a stale client's save cannot undo a
    check. The app never writes them either (`_orderServerKeys`).
  - `verify_medication_order(order, 'verified' | 'queried', note)`: needs
    the permission and a live order; a query needs a note. Logs a VERIFY or
    QUERY action on the order and sends a `pharmacy_query` notification to
    the prescriber, linking to the medication tab.
- App: `VerificationStatus` and the verification fields on
  `MedicationOrder`; `verifyMedicationOrder` on every database service.
- Portal: "Needs verification" and "Queried" filters; within a priority,
  orders waiting on the pharmacy come first. Cards show the check and who
  made it, with Verify and Query buttons for users who can verify.
- Ward: `MedicationVerificationBadge` beside the order name in the
  scheduled, STAT, PRN and continuous sections of the medication chart
  (Unverified, Pharmacy query with the question, Verified with who and
  when). The plan history shows VERIFIED and PHARMACY QUERY actions.
- Not done: §5's stamp of the verification status on each administration.
  `medication_administration` has no metadata column, so it needs its own
  migration.
- Tests: `test/medication_verification_test.dart` (12 tests).

### Phase 3 status: implemented 2026-09-12 (not yet committed or deployed)

- Migration `20260912200000_dispensing.sql`:
  - `dispense_events` (issue, refill, return, take-home; batch, expiry,
    dispensed by, received by), readable by any active user and written only
    by the RPC. `stock_item_id` is there without its foreign key until
    Phase 4.
  - `medication_orders.supply` jsonb: `{quantityOnWard, unit,
    lastDispensedAt, suppliedUntil}`. Changed from §3.3's design:
    `estimatedRunOutAt` is not computed from the schedule, because turning
    mg doses into tablets needs numeric strengths the formulary doesn't
    hold. The pharmacist enters "days covered", and a refill extends
    `suppliedUntil` from the later of now and the current date.
  - The guard from Phase 2 now protects `supply` as well, and the app never
    writes it. A regimen change carries the supply to the new order and
    empties the old one, so a dose change is not a return.
  - `dispense_medication_order(...)` needs `dispense_medication`. Issue,
    refill and take-home need a live order and an unexpired batch. A return
    cannot exceed what is on the ward, and `p_settle` records that nothing
    more will come back (a return of 0). It logs DISPENSE or DISPENSE
    RETURN on the order. It does not wait for verification.
  - `pharmacy_return` to `dispense_medication` holders when an order stops
    with stock on the ward. This is a deferred constraint trigger, so a
    regimen change's carry-over is seen first.
  - `sweep_pharmacy_resupply()`, scheduled hourly by pg_cron when it is
    available, sends `pharmacy_resupply` when a live order's supply runs out
    within 24 hours, once per supply period.
- App: `DispenseKind`, `SupplyState`, `MedicationSupply` (with `after`,
  mirroring the RPC) and `DispenseEvent` in the medication models;
  `MedicationOrder.supply` and `isLive`; `dispenseMedication` and
  `getDispenseEventsSinceStream` on every database service. The pharmacy
  stream now also carries stopped orders with stock still on the ward.
- Portal: "Needs supply" and "To return" filters, with stopped orders
  listed last. Cards show what is on the ward and until when, plus
  Dispense/Refill and Return buttons for users who can dispense. The
  dispense dialog warns when the order is unverified or queried. A
  "Dispensing log" view shows one day grouped by ward, with previous and
  next day and Copy text (the same approach as the fluid balance report).
- Ward: `MedicationSupplyBadge` beside the verification badge (Supply to
  date, Supply ends time, Supply ran out). It shows nothing when the
  pharmacy has supplied nothing, since many drugs come from ward stock.
- Take-home supplies are recorded but have no screen yet; that is Phase 5.
- Tests: `test/dispensing_test.dart` (17 tests).

### Phase 4 status: implemented 2026-09-12 (not yet committed or deployed)

- Migration `20260912300000_pharmacy_stock.sql`:
  - `manage_stock` permission for `pharmacist` and `admin`.
  - `stock_items`: product, location (`pharmacy`, or free text such as a
    ward), batch, expiry, quantity on hand and unit. It is unique per
    product, location and batch.
  - `stock_movements`: a signed ledger (receipt, dispense, return, transfer
    in and out, count, expired and damaged write-offs), each row with the
    balance it left. A before-insert trigger applies the movement and
    refuses one that would go below zero. Nothing edits a movement, so the
    ledger read in order is the controlled drug register.
  - Both tables are readable by any active user and written only by
    functions: `receive_stock`, `adjust_stock` (a count takes the quantity
    counted, a write-off the quantity removed), `transfer_stock` and
    `set_reorder_level`.
  - Controlled drugs: every movement needs a witness who is another active
    member of staff (`pharmacy_check_witness`). `pharmacy_witness_candidates()`
    lists them, because `profiles` may not be readable to pharmacy staff.
  - `drug_products.reorder_level`, set only by `set_reorder_level`. The app
    never sends it with a formulary edit.
  - `dispense_medication_order` gains `p_stock_item_id` and
    `p_witness_id`. An issue comes off the batch and a return goes back into
    it. The batch must be the prescribed product and in date, and its batch,
    expiry and unit become the event's. `dispense_events` gains
    `witness_id` and `witness_name`, plus the `stock_item_id` foreign key.
  - `sweep_pharmacy_stock()` runs daily at 06:00 when pg_cron is available.
    It sends `pharmacy_low_stock` (in-date pharmacy stock at or below the
    reorder level) and `pharmacy_expiry` (batches with stock expiring
    within 90 days, or already expired) to `manage_stock` holders, once a
    week per item.
- App: `pharmacy_stock.dart` (`StockItem`, `StockMovement`,
  `StockMovementKind`, `StaffRef`, `ProductStock` with `build` and
  first-expiry-first `dispensable`); `DrugProduct.reorderLevel`; the stock
  methods on every database service.
- Portal: a Stock view lists each product's usable pharmacy stock, reorder
  level and next expiry, and every batch anywhere. It flags low, expiring,
  expired and controlled stock. Buttons: Receive, Count, Write off,
  Transfer, Reorder level, and History (Register for a controlled drug),
  with Copy text.
- Dispensing: the dialog offers the pharmacy's in-date batches,
  earliest-expiring first, and uses the batch's unit. A return can go back
  into a batch. A controlled drug asks for a witness.
- Notifications: the bell now has icons for every pharmacy category.
- Tests: `test/pharmacy_stock_test.dart` (15 tests).

### Phase 5 status: implemented 2026-09-12 (not yet committed or deployed)

- Take-home medicines, as a pharmacy view rather than a new step in the
  discharge dialog. The prescriber's take-home list is already on the
  disposition order (`takeHomeMedications`, free text), and a discharge
  leaves medication orders untouched, so the pharmacy can supply from the
  live orders before or just after the patient leaves.
  - Migration `20260912400000_pharmacy_discharge.sql`: the trigger
    `actions_notify_pharmacy_discharge` sends `pharmacy_discharge` to
    `dispense_medication` holders when an open disposition order sends the
    patient out of hospital (discharge home, left against medical advice,
    referral, OPD follow-up). There is one notification per order, saying
    how many take-home medicines it lists. It also adds an index on
    `dispense_events (encounter_id, dispensed_at)`.
  - `pharmacy_discharges.dart`: `PharmacyDischarge.build` lists open
    go-home orders and those carried out in the last 72 hours. Each lists
    the visit's live prescriptions, plus any stopped one already given to
    take home, and each line's take-home supplies. `takeHomeText` is the
    patient's list: what was supplied and how to take it, what the
    prescriber listed, and what the pharmacy did not supply.
  - Portal, Discharges view: one card per patient, showing the
    prescriber's list, each prescription with Supply or Supply more (the
    dispense dialog in take-home mode: batch, days, "Given to (patient or
    carer)", and a witness for controlled drugs), and Copy take-home list.
    A take-home supply comes off pharmacy stock but not the ward's supply.
- Consumption report.
  - `pharmacy_reports.dart`: `ConsumptionReport.build`, per product over
    the period. Receipts, write-offs and counts come from the stock
    ledger. Issues, returns and take-home supplies come from dispense
    events, including drugs prescribed by name. It also gives in-date
    pharmacy stock now, average daily use and days of stock left, per-ward
    counts, and `toCsv`.
  - Portal, Reports view: the last 7, 30 or 90 days, as a table with days
    left under 7 in red, per-ward totals, and Copy CSV.
- Services: `getDispositionOrdersStream` and `getStockMovementsSinceStream`
  on every database service. `MockDatabaseService.addClinicalActionForTest`
  seeds a disposition order for tests.
- Tests: `test/pharmacy_discharge_test.dart` (10 tests).
- With this, every phase in §7 is implemented.

Tests per phase, in the existing style (`test/*_test.dart`): model
round-trips, queue projection (sorting and filters are pure functions over
`List<MedicationOrder>`), supply run-out arithmetic, stock ledger arithmetic
including the refusal of a negative balance.

## 8. Decisions to confirm before Phase 2

1. **Soft gate** on unverified orders (recommended, described above) versus
   a hard block on non-stat administration until verified.
2. **Scope of stock**: pharmacy-only stock, or ward stock too (the
   `location` column allows both; ward stock adds transfers and a ward-side
   count).
3. **Formulary source**: the ICRC standard catalogue CSV, or start with the
   drugs already appearing in `medication_orders.medication_name`.
